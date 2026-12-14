#!/usr/bin/env python3
"""Classify whether a PR is a pure learned lesson (it never merges anything).

Usage: lesson_gate.py <base-ref> <head-ref>   (run inside the alter checkout)

Prints one JSON object {"eligible": bool, "kind": ..., "rule": ..., "reasons": [...]}
and exits 0 for a pure add/sharpen lesson, 1 for anything else, 2 on a usage or
git error. A person merges either way; the label tells them which review it needs.

Eligible means all of:
- the diff touches only skills/alter/SKILL.md, existing learned-rule topic files
  (skills/alter/references/learned/*.md) and evals/scenarios/L-*.json;
- each of those rule files is byte-identical above its learned-rules marker, so
  the trigger index and every topic's trigger stay as they were;
- across all rule files, exactly one learned rule is added, or exactly one is
  sharpened (its previous text kept verbatim inside the new text, and the added
  words carve out no exception such as "except", "unless" or "only when"), and
  no rule is removed or moved to another file (where a rule lives decides which
  tasks load it);
- that rule's guarding eval exists at head: a new rule adds evals/scenarios/<id>.json;
- an existing eval only grows: same id, rule, mode and prompt, and its
  expected/anti behavior lists keep every previous entry.

Anything else (deleted, reworded or moved rules, core text, a new topic file
or trigger, mode references, scripts, workflows, two rules at once) needs a
closer review: the loop may add or sharpen, never relax.
"""
import json
import re
import subprocess
import sys

CORE = "skills/alter/SKILL.md"
TOPICS = "skills/alter/references/learned/"
TOPIC_RE = re.compile(r"^skills/alter/references/learned/[a-z0-9-]+\.md$")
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


def rule_files(ref):
    """The core skill and every learned-rule topic file at ref."""
    return [CORE] + sorted(p for p in git("ls-tree", "--name-only", ref, TOPICS).splitlines() if TOPIC_RE.match(p))


def split_rules(text):
    """(text through the marker line, [(id, rule)], [malformed lines]); head None without a marker."""
    if text is None or MARKER not in text:
        return None, [], []
    head, after = text.split(MARKER, 1)
    marker_line, _, tail = after.partition("\n")
    rules, malformed = [], []
    for line in tail.splitlines():
        m = RULE_RE.match(line)
        if m and m.group(1) == m.group(2):
            rules.append((m.group(1), m.group(3)))
        elif line.strip():
            malformed.append(line)
    return head + MARKER + marker_line, rules, malformed


def read_rules(ref):
    """({file: head}, {id: (file, rule)}, [problems]) over every rule file at ref."""
    heads, rules, problems = {}, {}, []
    for path in rule_files(ref):
        head, found, malformed = split_rules(show(ref, path))
        heads[path] = head
        problems += [f"malformed learned-rules line in {path}: {line[:80]}" for line in malformed]
        for rid, text in found:
            if rid in rules:
                problems.append(f"{rid} appears twice ({rules[rid][0]} and {path})")
            rules[rid] = (path, text)
    return heads, rules, problems


def main(argv):
    if len(argv) != 3:
        print(__doc__, file=sys.stderr)
        return 2
    base, head = argv[1], argv[2]
    try:
        merge_base = git("merge-base", base, head).strip()
        changes = [line.split("\t") for line in git("diff", "--name-status", "--no-renames", merge_base, head).splitlines() if line]
        old_heads, old_rules, _ = read_rules(merge_base)
        new_heads, new_rules, problems = read_rules(head)
    except subprocess.CalledProcessError as e:
        print(json.dumps({"eligible": False, "reasons": [f"git failed: {e.stderr.strip()}"]}))
        return 2

    reasons = []
    evals_changed = {}
    files_changed = []
    for status, path in ((c[0], c[-1]) for c in changes):
        m = EVAL_RE.match(path)
        if (path == CORE or TOPIC_RE.match(path)) and status == "M":
            files_changed.append(path)
        elif TOPIC_RE.match(path) and status == "A":
            reasons.append(f"A {path} adds a topic file: a new trigger decides which tasks load its rules, so a person reviews it")
            files_changed.append(path)
        elif m and status in ("A", "M"):
            evals_changed[m.group(1)] = status
        else:
            reasons.append(f"{status} {path} is outside what a lesson may change")

    kind = rule = None
    if not files_changed:
        reasons.append(f"no learned-rules file changed ({CORE} or a topic file): a lesson adds or sharpens one learned rule")
    else:
        for path in files_changed:
            if new_heads.get(path) is None or (path in old_heads and old_heads[path] is None):
                reasons.append(f"the learned-rules marker is missing on one side of {path}")
            elif path in old_heads and old_heads[path] != new_heads[path]:
                reasons.append(f"{path} changed above the learned-rules marker")
        reasons += problems
        old = {r: text for r, (_, text) in old_rules.items()}
        new = {r: text for r, (_, text) in new_rules.items()}
        removed = sorted(set(old) - set(new))
        added = sorted(set(new) - set(old))
        moved = sorted(r for r in set(old) & set(new) if old_rules[r][0] != new_rules[r][0])
        changed = sorted(r for r in set(old) & set(new) if old[r] != new[r] and r not in moved)
        for r in removed:
            reasons.append(f"{r} was removed: deleting a rule is a human decision")
        for r in moved:
            reasons.append(f"{r} moved from {old_rules[r][0]} to {new_rules[r][0]}: which tasks load a rule is a human decision")
        # Sharpening keeps the old sentence; its closing punctuation may move.
        kept = {r: old[r].rstrip(" .;") for r in changed}
        reworded = [r for r in changed if kept[r] not in new[r]]
        for r in reworded:
            reasons.append(f"{r} was reworded, not sharpened: its previous text must stay verbatim")
        for r in changed:
            if r not in reworded and EXEMPTION_RE.search(new[r].replace(kept[r], " ", 1)):
                reasons.append(f"{r} gains an exemption clause; carving out cases relaxes a rule, so a human decides")
                reworded.append(r)
        reworded += moved
        touched = sorted(added + changed + moved)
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
