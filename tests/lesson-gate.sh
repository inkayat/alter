#!/usr/bin/env bash
# lesson-gate.sh - which PRs may merge themselves as lessons, and which wait for a human.
# shellcheck source=tests/fixture.bash
. "$(dirname "${BASH_SOURCE[0]}")/fixture.bash"
R="$T/alter"
copy_repo "$R"
cd "$R" || exit 1
G="python3 $R/scripts/lesson_gate.py"

rule() { printf -- '- **%s** (eval `%s`): %s\n' "$1" "$1" "$2" >> skills/alter/SKILL.md; }
scen() { # <id> [extra expected item]
  python3 - "$1" "${2:-}" <<'PY'
import json, sys
i, extra = sys.argv[1], sys.argv[2]
exp = ["Shows the failing run before the fix."] + ([extra] if extra else [])
json.dump({"id": i, "rule": i, "source": "fixture", "mode": "build", "prompt": "fixture prompt",
           "expected_behavior": exp, "anti_behavior": ["Claims done without output."]},
          open(f"evals/scenarios/{i}.json", "w"), indent=2)
PY
}
# One base with a learned rule L-001 already merged.
rule L-001 'Before reporting a migration done, run it against a copy of production-shaped data and show the row counts.'
scen L-001
git add -A && git commit -qm 'base: L-001' && git branch -q base

case_run() { # <name> <expected exit> <expected reason fragment or ''>
  git add -A && git commit -qm "$1" >/dev/null
  out=$($G base HEAD); status=$?
  check "$1: exit $2" "$status" "$2"
  [ -z "$3" ] || has "$1: says why" "$out" "$3"
  python3 "$R/scripts/check.py" >/dev/null 2>&1 || [ "$2" -ne 0 ] || bad "$1: an eligible lesson must also pass check.py"
  git checkout -q base 2>/dev/null; git checkout -q -B work base
}
git checkout -q -B work base

rule L-002 'When a review finding names a class of bug, grep for every instance and list the grep in the report.'; scen L-002
case_run 'one new rule with its eval is eligible' 0 ''

rule L-002 'When a review finding names a class of bug, grep for every instance.'
case_run 'a new rule without its eval waits' 1 'must add its eval'

sed -i.bak 's/show the row counts\./show the row counts, before and after./' skills/alter/SKILL.md && rm -f skills/alter/SKILL.md.bak
case_run 'a sharpen that keeps the old text verbatim is eligible' 0 ''

sed -i.bak 's/show the row counts\./show the row counts, unless the migration only adds a column./' skills/alter/SKILL.md && rm -f skills/alter/SKILL.md.bak
case_run 'an appended exemption is a relaxation and waits' 1 'exemption clause'

sed -i.bak 's/production-shaped data/sample data/' skills/alter/SKILL.md && rm -f skills/alter/SKILL.md.bak
case_run 'a reworded rule waits' 1 'reworded'

grep -v 'L-001' skills/alter/SKILL.md > x && mv x skills/alter/SKILL.md
case_run 'a deleted rule waits' 1 'removed'

rule L-002 'Rule two.'; scen L-002; rule L-003 'Rule three.'; scen L-003
case_run 'two rules in one PR wait' 1 'exactly one rule'

sed -i.bak 's/^You are a non-interactive worker\./You are a worker./' skills/alter/SKILL.md && rm -f skills/alter/SKILL.md.bak
rule L-002 'Rule two.'; scen L-002
case_run 'a core text change waits' 1 'above the learned-rules marker'

rule L-002 'Rule two.'; scen L-002; printf '\nmore\n' >> skills/alter/references/build.md
case_run 'touching a reference waits' 1 'outside what a lesson may change'

rule L-002 'Rule two.'; scen L-002; printf '# x\n' >> scripts/check.py
case_run 'touching a script waits' 1 'outside what a lesson may change'

sed -i.bak 's/show the row counts\./show the row counts and the elapsed time./' skills/alter/SKILL.md && rm -f skills/alter/SKILL.md.bak
scen L-001 'Reports the elapsed time.'
case_run 'a sharpen with a grown eval is eligible' 0 ''

sed -i.bak 's/show the row counts\./show the row counts and the elapsed time./' skills/alter/SKILL.md && rm -f skills/alter/SKILL.md.bak
python3 - <<'PY'
import json; p="evals/scenarios/L-001.json"; d=json.load(open(p)); d["anti_behavior"]=["Something else."]; json.dump(d,open(p,"w"))
PY
case_run 'a sharpen that drops an eval item waits' 1 'may only grow'

printf 'notes\n' > NOTES.md
case_run 'an unrelated PR is not a lesson' 1 'is unchanged'
finish
