#!/usr/bin/env bash
# lesson-gate.sh - which PRs the gate labels as pure lessons and which as
# needs-human (a person merges either way), and check.py's provenance rules for
# learned-rule evals.
# shellcheck source=tests/fixture.bash
. "$(dirname "${BASH_SOURCE[0]}")/fixture.bash"
R="$T/alter"
copy_repo "$R" || exit 1
cd "$R" || exit 1
G="python3 $R/scripts/lesson_gate.py"

rule() { printf -- '- **%s** (eval `%s`): %s\n' "$1" "$1" "$2" >> skills/alter/SKILL.md; }
scen() { # <id> [extra expected item] [source]
  python3 - "$1" "${2:-}" "${3:-local:fixture-class - a generic class of miss}" <<'PY'
import json, sys
i, extra, source = sys.argv[1], sys.argv[2], sys.argv[3]
exp = ["Shows the failing run before the fix."] + ([extra] if extra else [])
json.dump({"id": i, "rule": i, "source": source, "mode": "build", "prompt": "fixture prompt",
           "expected_behavior": exp, "anti_behavior": ["Claims done without output."]},
          open(f"evals/scenarios/{i}.json", "w"), indent=2)
PY
}
# One base with a learned rule L-001 already merged in the core skill, and
# L-010 in an indexed topic file.
L1='Before reporting a migration done, run it against a copy of production-shaped data and show the row counts.'
L10='Before editing a shared fixture, list every test that reads it.'
TOPIC=skills/alter/references/learned/fixture-topic.md
trule() { printf -- '- **%s** (eval `%s`): %s\n' "$1" "$1" "$2" >> "$TOPIC"; }
rule L-001 "$L1"
scen L-001
add_topic "$R" fixture-topic 'edit a shared fixture' || exit 1
trule L-010 "$L10"
scen L-010
git add -A && git commit -qm 'base: L-001, L-010' && git branch -q base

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
case_run 'an unrelated PR is not a lesson' 1 'no learned-rules file changed'

# --- a rule in a topic file is held to the same add/sharpen-only gate ---------------
trule L-011 'Before renaming a fixture, grep the suite for its old name.'; scen L-011
case_run 'one new scoped rule with its eval is eligible' 0 ''

trule L-011 'Before renaming a fixture, grep the suite for its old name.'
case_run 'a new scoped rule without its eval waits' 1 'must add its eval'

sed -i.bak 's/list every test that reads it\./list every test that reads it and run them./' "$TOPIC" && rm -f "$TOPIC.bak"
case_run 'a scoped sharpen that keeps the old text verbatim is eligible' 0 ''

sed -i.bak 's/list every test that reads it\./list every test that reads it, unless the fixture is new./' "$TOPIC" && rm -f "$TOPIC.bak"
case_run 'an exemption appended to a scoped rule waits' 1 'exemption clause'

sed -i.bak 's/list every test/list some tests/' "$TOPIC" && rm -f "$TOPIC.bak"
case_run 'a reworded scoped rule waits' 1 'reworded'

grep -v 'L-010' "$TOPIC" > x && mv x "$TOPIC"
case_run 'a deleted scoped rule waits' 1 'removed'

grep -v 'L-010' "$TOPIC" > x && mv x "$TOPIC"; rule L-010 "$L10"
case_run 'moving a scoped rule into the core waits' 1 "L-010 moved from $TOPIC to skills/alter/SKILL.md"

grep -v 'L-001' skills/alter/SKILL.md > x && mv x skills/alter/SKILL.md; trule L-001 "$L1"
case_run 'moving a core rule into a topic file waits' 1 "L-001 moved from skills/alter/SKILL.md to $TOPIC"

sed -i.bak 's/^Fixture topic\./Fixture topic. Read it for every task./' "$TOPIC" && rm -f "$TOPIC.bak"
trule L-011 'Rule eleven.'; scen L-011
case_run 'a topic header change waits' 1 "$TOPIC changed above the learned-rules marker"

add_topic "$R" second-topic 'rename a fixture' || exit 1
printf -- '- **L-011** (eval `L-011`): Rule eleven.\n' >> skills/alter/references/learned/second-topic.md; scen L-011
case_run 'a new topic file with its index row waits' 1 'adds a topic file'

trule L-011 'Rule eleven.'; scen L-011; rule L-012 'Rule twelve.'; scen L-012
case_run 'a scoped and a core rule at once wait' 1 'exactly one rule'

trule L-001 "$L1"
case_run 'a rule id that already lives in another file waits' 1 'L-001 appears twice'

printf 'Not a rule line.\n' >> "$TOPIC"
case_run 'a malformed line in a topic file waits' 1 'malformed learned-rules line'

# --- check.py: a learned rule's public provenance stays generic ---------------------
rule L-002 'Rule two.'; scen L-002 '' 'fixture'
out=$(python3 "$R/scripts/check.py" 2>&1); check 'an eval source without local:<slug> or an issue URL fails check.py' "$?" 1
has 'check.py names the provenance shape' "$out" "source must be 'local:<slug>"
git checkout -q -- . && git clean -qfd
rule L-002 'Rule two.'; scen L-002 '' 'https://github.com/o/r/issues/7 - a generic class of miss'
out=$(python3 "$R/scripts/check.py" 2>&1); check 'a shared observation issue URL is accepted provenance' "$?" 0
git checkout -q -- . && git clean -qfd
rule L-002 'Rule two.'; scen L-002 'Reads /Users/someone/project/notes.txt first.'
out=$(python3 "$R/scripts/check.py" 2>&1); check 'a home-directory path in a learned-rule eval fails check.py' "$?" 1
git checkout -q -- . && git clean -qfd
finish
