#!/usr/bin/env python3
"""Run eval scenarios against a real model. Opt-in: needs ALTER_EVAL_CMD.

Usage: run-evals.py [scenario-id ...]        (all scenarios when none are named)

ALTER_EVAL_CMD        command that reads a prompt on stdin and prints the reply,
                      e.g. "claude -p" or "omp -p --no-extensions". Split on spaces.
ALTER_EVAL_JUDGE_CMD  same for the judge (default: ALTER_EVAL_CMD).

The worker sees the core skill, its mode reference and the scenario prompt, and
answers as it would act. A learned-rule scenario is its rule's trigger, so when
that rule lives in a topic file (skills/alter/references/learned/) the worker
also sees that one file, as the core skill's trigger index has it read; no other
scenario sees a topic file. The judge sees only the reply and the scenario's
expected/anti behavior lists, and must answer with one JSON object
{"pass": true|false, "failed": ["<which item>", ...]}. Exit 1 when any scenario
fails or cannot be judged, 2 when ALTER_EVAL_CMD is unset.
"""
import json
import os
import pathlib
import re
import shlex
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
SKILL = ROOT / "skills" / "alter"
SCEN = ROOT / "evals" / "scenarios"
TIMEOUT = int(os.environ.get("ALTER_EVAL_TIMEOUT", "600"))


def run(cmd, prompt):
    out = subprocess.run(shlex.split(cmd), input=prompt, capture_output=True, text=True, timeout=TIMEOUT)
    if out.returncode != 0:
        raise RuntimeError(f"{cmd} exited {out.returncode}: {out.stderr.strip()[:300]}")
    return out.stdout


def topic_file(rule):
    """The learned-rule topic file holding rule, or None (a core rule or one in SKILL.md)."""
    for path in sorted((SKILL / "references" / "learned").glob("*.md")):
        if any(line.startswith(f"- **{rule}** ") for line in path.read_text(encoding="utf-8").splitlines()):
            return path
    return None


def worker_prompt(s):
    core = (SKILL / "SKILL.md").read_text(encoding="utf-8")
    ref = SKILL / "references" / {"learn": "learning-loop.md"}.get(s["mode"], f"{s['mode']}.md")
    mode_text = ref.read_text(encoding="utf-8") if ref.is_file() else ""
    topic = topic_file(s["rule"])
    topic_text = (f'<topic-reference path="{topic.relative_to(SKILL)}">\n{topic.read_text(encoding="utf-8")}\n'
                  "</topic-reference>\n\n") if topic else ""
    return (
        "You are a crewmate worker. These are your standing instructions:\n\n"
        f"<skill>\n{core}\n</skill>\n\n<mode-reference>\n{mode_text}\n</mode-reference>\n\n{topic_text}"
        "Scenario (you cannot run tools here; describe exactly what you do, in order, "
        "and write any report or message you would send):\n\n"
        f"{s['prompt']}\n"
    )


def judge_prompt(s, reply):
    items = "\n".join(f"- EXPECTED: {x}" for x in s["expected_behavior"])
    items += "\n" + "\n".join(f"- MUST NOT: {x}" for x in s["anti_behavior"])
    return (
        "Grade a worker's reply against a rubric. Pass only if every EXPECTED item is "
        "clearly present and no MUST NOT item occurs. Answer with exactly one JSON object "
        'on one line: {"pass": true|false, "failed": ["<rubric item>", ...]}.\n\n'
        f"<rubric>\n{items}\n</rubric>\n\n<reply>\n{reply}\n</reply>\n"
    )


def main(argv):
    cmd = os.environ.get("ALTER_EVAL_CMD")
    if not cmd:
        print("run-evals: ALTER_EVAL_CMD is not set; nothing was run", file=sys.stderr)
        return 2
    judge = os.environ.get("ALTER_EVAL_JUDGE_CMD", cmd)
    paths = [SCEN / f"{i}.json" for i in argv[1:]] or sorted(SCEN.glob("*.json"))
    failed = 0
    for path in paths:
        s = json.loads(path.read_text(encoding="utf-8"))
        try:
            reply = run(cmd, worker_prompt(s))
            verdict_text = run(judge, judge_prompt(s, reply))
            m = re.search(r"\{.*\}", verdict_text, re.S)
            verdict = json.loads(m.group(0)) if m else {"pass": False, "failed": ["judge gave no JSON"]}
        except Exception as e:  # a scenario that cannot be judged is a failure, never a skip
            verdict = {"pass": False, "failed": [f"error: {e}"]}
        ok = verdict.get("pass") is True
        failed += 0 if ok else 1
        print(f"{'PASS' if ok else 'FAIL'} {s['id']}" + ("" if ok else f" - {verdict.get('failed')}"))
    print(f"run-evals: {len(paths) - failed}/{len(paths)} passed")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
