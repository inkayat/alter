#!/usr/bin/env python3
"""Structural checks for the alter repository. Offline, no model calls.

Fails (exit 1) when:
- a skill's frontmatter is missing its name/description or the name differs
  from its directory;
- the core skill grows past its size limit, loses the learned-rules marker, or
  points its mode table at a reference file that does not exist;
- a learned rule is malformed, duplicated, has no guarding eval, or names a
  home-directory path;
- an eval scenario breaks the schema in evals/README.md, guards a rule that
  does not exist, or (for a learned rule) carries identifying provenance: its
  source is not `local:<slug> - ...` or a shared observation issue URL, or any
  of its text names a home-directory path;
- skills/external.lock has a malformed row.
"""
import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
CORE = ROOT / "skills" / "alter" / "SKILL.md"
SCEN = ROOT / "evals" / "scenarios"
MARKER = "<!-- learned-rules"
RULE_RE = re.compile(r"^- \*\*(L-\d{3})\*\* \(eval `(L-\d{3})`\): (\S.*)$")
CORE_MAX_LINES = 350
EVAL_KEYS = {"id": str, "rule": str, "source": str, "mode": str, "prompt": str,
             "expected_behavior": list, "anti_behavior": list}
MODES = {"build", "fix", "review", "qa", "research", "learn", "any"}
# Learned-rule provenance stays generic: this repository is public.
LEARNED_SOURCE_RE = re.compile(
    r"^(local:[a-z0-9]+(-[a-z0-9]+)*|https://github\.com/[\w.-]+/[\w.-]+/issues/\d+) - \S")
HOME_PATH_RE = re.compile(r"(/Users/|/home/)[^/\s]")

errors = []


def err(msg):
    errors.append(msg)


def frontmatter(path):
    text = path.read_text(encoding="utf-8")
    m = re.match(r"^---\n(.*?)\n---\n", text, re.S)
    if not m:
        return None
    fields = {}
    for line in m.group(1).splitlines():
        if ":" in line and not line.startswith(" "):
            k, v = line.split(":", 1)
            fields[k.strip()] = v.strip()
    return fields


def learned_rules(text):
    """Return {id: text} for the learned-rules section, recording errors."""
    if MARKER not in text:
        err(f"{CORE.relative_to(ROOT)}: missing the '{MARKER}' marker")
        return {}
    rules = {}
    after = text.split(MARKER, 1)[1]
    tail = after.split("\n", 1)[1] if "\n" in after else ""
    for n, line in enumerate(tail.splitlines(), 1):
        if not line.strip():
            continue
        m = RULE_RE.match(line)
        if not m:
            err(f"learned rules: line {n} after the marker is not '- **L-nnn** (eval `L-nnn`): <rule>': {line[:80]}")
            continue
        rid, eid, body = m.groups()
        if rid != eid:
            err(f"learned rules: {rid} names eval {eid}; they must match")
        if rid in rules:
            err(f"learned rules: {rid} appears twice")
        if HOME_PATH_RE.search(body):
            err(f"learned rules: {rid} names a home-directory path; rules are public and generic")
        rules[rid] = body
    return rules


def main():
    for skill in sorted((ROOT / "skills").glob("*/SKILL.md")):
        fm = frontmatter(skill)
        rel = skill.relative_to(ROOT)
        if fm is None:
            err(f"{rel}: no YAML frontmatter")
            continue
        if fm.get("name") != skill.parent.name:
            err(f"{rel}: frontmatter name {fm.get('name')!r} differs from directory {skill.parent.name!r}")
        if not fm.get("description"):
            err(f"{rel}: frontmatter description is empty")

    text = CORE.read_text(encoding="utf-8")
    lines = text.count("\n")
    if lines > CORE_MAX_LINES:
        err(f"skills/alter/SKILL.md has {lines} lines; the limit is {CORE_MAX_LINES} (prune or move detail to references/)")
    for ref in sorted(set(re.findall(r"`(references/[a-z0-9-]+\.md)`", text))):
        if not (CORE.parent / ref).is_file():
            err(f"skills/alter/SKILL.md points at missing {ref}")
    rules = learned_rules(text)

    guarded = set()
    for path in sorted(SCEN.glob("*.json")):
        rel = path.relative_to(ROOT)
        try:
            data = json.loads(path.read_text(encoding="utf-8"))
        except json.JSONDecodeError as e:
            err(f"{rel}: invalid JSON ({e})")
            continue
        if not isinstance(data, dict):
            err(f"{rel}: must be a JSON object")
            continue
        for key, typ in EVAL_KEYS.items():
            if not isinstance(data.get(key), typ) or not data.get(key):
                err(f"{rel}: '{key}' must be a non-empty {typ.__name__}")
        if data.get("id") != path.stem:
            err(f"{rel}: id {data.get('id')!r} must equal the file name {path.stem!r}")
        if data.get("mode") not in MODES:
            err(f"{rel}: mode must be one of {sorted(MODES)}")
        for key in ("expected_behavior", "anti_behavior"):
            if isinstance(data.get(key), list) and not all(isinstance(x, str) and x.strip() for x in data[key]):
                err(f"{rel}: every '{key}' entry must be a non-empty string")
        rule = data.get("rule")
        if path.stem.startswith("L-"):
            if rule != path.stem:
                err(f"{rel}: a learned-rule eval must guard its own id ({path.stem}), not {rule!r}")
            if rule not in rules:
                err(f"{rel}: guards {rule}, which is not in the learned rules")
            guarded.add(rule)
            if isinstance(data.get("source"), str) and not LEARNED_SOURCE_RE.match(data["source"]):
                err(f"{rel}: source must be 'local:<slug> - <class of miss>' or '<shared observation issue URL> - <class of miss>'")
            texts = [v for v in data.values() if isinstance(v, str)]
            texts += [x for k in ("expected_behavior", "anti_behavior") for x in (data.get(k) or []) if isinstance(x, str)]
            if any(HOME_PATH_RE.search(t) for t in texts):
                err(f"{rel}: names a home-directory path; learned-rule evals are public and synthetic")
        elif rule != "core":
            err(f"{rel}: a non-L eval must have rule 'core'")
    for rid in sorted(set(rules) - guarded):
        err(f"learned rule {rid} has no evals/scenarios/{rid}.json")

    lock = ROOT / "skills" / "external.lock"
    for n, line in enumerate(lock.read_text(encoding="utf-8").splitlines(), 1):
        if not line.strip() or line.startswith("#"):
            continue
        cols = line.split("\t")
        if len(cols) != 5 or not re.fullmatch(r"[0-9a-f]{40}", cols[2]) or not re.fullmatch(r"[\w.-]+/[\w.-]+", cols[1]):
            err(f"skills/external.lock:{n}: expected <id> <owner/repo> <40-hex sha> <path> <name>, tab-separated")

    if errors:
        for e in errors:
            print(f"FAIL {e}")
        print(f"check: {len(errors)} problem(s)")
        return 1
    print(f"check: ok ({len(rules)} learned rule(s), {len(list(SCEN.glob('*.json')))} eval scenario(s))")
    return 0


if __name__ == "__main__":
    sys.exit(main())
