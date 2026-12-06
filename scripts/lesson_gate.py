#!/usr/bin/env python3
"""Classify whether a PR is a pure learned lesson (it never merges anything).

Usage: lesson_gate.py <base-ref> <head-ref>   (run inside the alter checkout)

Prints one JSON object {"eligible": bool, "kind": ..., "rule": ..., "reasons": [...]}
and exits 0 for a pure add/sharpen lesson, 1 for anything else, 2 on a usage or
git error. A person merges either way; the label tells them which review it needs.

Eligible means all of:
- the diff touches only skills/alter/SKILL.md and evals/scenarios/L-*.json;
- SKILL.md is byte-identical above the learned-rules marker;
- exactly one learned rule is added, or exactly one is sharpened (its previous
  text kept verbatim inside the new text, and the added words carve out no
  exception such as "except", "unless" or "only when"), and no rule is removed;
- that rule's guarding eval exists at head: a new rule adds evals/scenarios/<id>.json;
- an existing eval only grows: same id, rule, mode and prompt, and its
  expected/anti behavior lists keep every previous entry.

Anything else (deleted or reworded rules, core text, references, scripts,
workflows, two rules at once) needs a closer review: the loop may add or
sharpen, never relax.
"""
import json
import re
import subprocess
import sys

CORE = "skills/alter/SKILL.md"
MARKER = "<!-- learned-rules"
RULE_RE = re.compile(r"^- \*\*(L-\d{3})\*\* \(eval `(L-\d{3})`\): (\S.*)$")
EVAL_RE = re.compile(r"^evals/scenarios/(L-\d{3})\.json$")
# Appended text that carves out cases loosens a rule even when the old text stays.
EXEMPTION_RE = re.compile(
    r"\b(except|unless|excluding|exempt\w*|not required|no need|need not|may skip|can skip|optional(ly)?|"
    r"only (when|if|for)|but not|does not apply|doesn't apply|other than|instead of)\b", re.I)


def git(*args):
    return subprocess.run(["git", *args], check=True, capture_output=True, text=True).stdout


def show(ref, path):
    try:
        return git("show", f"{ref}:{path}")
    except subprocess.CalledProcessError:
        return None


def split_core(text):
    if text is None or MARKER not in text:
        return None, {}
    head, after = text.split(MARKER, 1)
    marker_line, _, tail = after.partition("\n")
    rules = {}
    for line in tail.splitlines():
        m = RULE_RE.match(line)
        if m and m.group(1) == m.group(2):
            rules[m.group(1)] = m.group(3)
        elif line.strip():
            rules.setdefault("__malformed__", line)
    return head + MARKER + marker_line, rules


def main(argv):
    if len(argv) != 3:
        print(__doc__, file=sys.stderr)
        return 2
    base, head = argv[1], argv[2]
    try:
        merge_base = git("merge-base", base, head).strip()
        changes = [line.split("\t") for line in git("diff", "--name-status", "--no-renames", merge_base, head).splitlines() if line]
    except subprocess.CalledProcessError as e:
        print(json.dumps({"eligible": False, "reasons": [f"git failed: {e.stderr.strip()}"]}))
        return 2

    reasons = []
    evals_changed = {}
    core_changed = False
    for status, path in ((c[0], c[-1]) for c in changes):
        m = EVAL_RE.match(path)
        if path == CORE and status == "M":
            core_changed = True
        elif m and status in ("A", "M"):
            evals_changed[m.group(1)] = status
        else:
            reasons.append(f"{status} {path} is outside what a lesson may change")

    kind = rule = None
    if not core_changed:
        reasons.append(f"{CORE} is unchanged: a lesson adds or sharpens one learned rule")
    else:
        old_head, old = split_core(show(merge_base, CORE))
        new_head, new = split_core(show(head, CORE))
        if old_head is None or new_head is None:
            reasons.append("the learned-rules marker is missing on one side")
        elif old_head != new_head:
            reasons.append(f"{CORE} changed above the learned-rules marker")
        if "__malformed__" in new:
            reasons.append(f"malformed learned-rules line: {new['__malformed__'][:80]}")
        removed = sorted(set(old) - set(new) - {"__malformed__"})
        added = sorted(set(new) - set(old) - {"__malformed__"})
        changed = sorted(r for r in set(old) & set(new) if old[r] != new[r] and r != "__malformed__")
        for r in removed:
            reasons.append(f"{r} was removed: deleting a rule is a human decision")
        # Sharpening keeps the old sentence; its closing punctuation may move.
        kept = {r: old[r].rstrip(" .;") for r in changed}
        reworded = [r for r in changed if kept[r] not in new[r]]
        for r in reworded:
            reasons.append(f"{r} was reworded, not sharpened: its previous text must stay verbatim")
        for r in changed:
            if r not in reworded and EXEMPTION_RE.search(new[r].replace(kept[r], " ", 1)):
                reasons.append(f"{r} gains an exemption clause; carving out cases relaxes a rule, so a human decides")
                reworded.append(r)
        touched = added + changed
        if len(touched) != 1:
            reasons.append(f"a lesson changes exactly one rule; this changes {len(touched)} ({', '.join(touched) or 'none'})")
        elif not reworded:
            rule = touched[0]
            kind = "add" if added else "sharpen"
            if show(head, f"evals/scenarios/{rule}.json") is None:
                reasons.append(f"{rule} has no guarding eval evals/scenarios/{rule}.json")
            if kind == "add" and evals_changed.get(rule) != "A":
                reasons.append(f"new rule {rule} must add its eval in the same PR")
        for eid in evals_changed:
            if eid != rule:
                reasons.append(f"evals/scenarios/{eid}.json changed but the lesson is about {rule}")

    for eid, status in evals_changed.items():
        if status != "M":
            continue
        try:
            before = json.loads(show(merge_base, f"evals/scenarios/{eid}.json") or "{}")
            after = json.loads(show(head, f"evals/scenarios/{eid}.json") or "{}")
        except json.JSONDecodeError:
            reasons.append(f"evals/scenarios/{eid}.json is not valid JSON on one side")
            continue
        for key in ("id", "rule", "mode", "prompt"):
            if before.get(key) != after.get(key):
                reasons.append(f"evals/scenarios/{eid}.json changed '{key}': an eval may only grow")
        for key in ("expected_behavior", "anti_behavior"):
            missing = [x for x in before.get(key, []) if x not in after.get(key, [])]
            if missing:
                reasons.append(f"evals/scenarios/{eid}.json dropped {len(missing)} '{key}' entr(y/ies): an eval may only grow")

    eligible = not reasons
    print(json.dumps({"eligible": eligible, "kind": kind, "rule": rule, "reasons": reasons}))
    return 0 if eligible else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
