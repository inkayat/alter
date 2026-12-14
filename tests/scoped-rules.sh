#!/usr/bin/env bash
# scoped-rules.sh - learned rules in topic files: check.py holds them to the
# same rules as core ones and keeps each topic behind exactly one trigger index
# row, and the eval runner shows a topic file only to the scenario of a rule it
# holds, while rules in the core skill stay visible to every scenario.
# shellcheck source=tests/fixture.bash
. "$(dirname "${BASH_SOURCE[0]}")/fixture.bash"
R="$T/alter"
copy_repo "$R" || exit 1
cd "$R" || exit 1
CORE=skills/alter/SKILL.md
TOPIC=skills/alter/references/learned/fixture-topic.md
OTHER=skills/alter/references/learned/other-topic.md
CORE_RULE='Before reporting done, quote the command that proved it.'
SCOPED_RULE='Before editing a shared fixture, list every test that reads it.'
OTHER_RULE='Before renaming a fixture, grep the suite for its old name.'

line() { printf -- '- **%s** (eval `%s`): %s\n' "$2" "$2" "$3" >> "$1"; }
scen() { # <id> <rule> <mode> [prompt]
  python3 - "$@" <<'PY'
import json, sys
i, rule, mode = sys.argv[1:4]
prompt = sys.argv[4] if len(sys.argv) > 4 else f"fixture situation for {i}"
source = "local:fixture-class - a generic class of miss" if rule != "core" else "fixture"
json.dump({"id": i, "rule": rule, "source": source, "mode": mode, "prompt": prompt,
           "expected_behavior": ["Does the fixture thing."], "anti_behavior": ["Skips it."]},
          open(f"evals/scenarios/{i}.json", "w"), indent=2)
PY
}
checkpy() { out=$(python3 "$R/scripts/check.py" 2>&1); status=$?; }

add_topic "$R" fixture-topic 'edit a shared fixture' || exit 1
add_topic "$R" other-topic 'rename a fixture' || exit 1
line "$CORE" L-001 "$CORE_RULE"; scen L-001 L-001 build
line "$TOPIC" L-010 "$SCOPED_RULE"; scen L-010 L-010 build 'Edit the shared fixture users.json.'
line "$OTHER" L-011 "$OTHER_RULE"; scen L-011 L-011 build
scen core-fixture-unrelated core research 'Find which licence the zlib project uses.'
git add -A && git commit -qm 'fixture: one core rule, two topics' >/dev/null

# --- check.py ---------------------------------------------------------------------
checkpy
check 'indexed topic files with guarded rules pass check.py' "$status" 0
has 'scoped rules count as learned rules' "$out" '3 learned rule(s)'

revert() { git checkout -q -- . && git clean -qfd; }
rm evals/scenarios/L-010.json; checkpy
check 'a scoped rule without its eval fails' "$status" 1
has 'it names the missing eval' "$out" 'learned rule L-010 has no evals/scenarios/L-010.json'
revert

grep -v 'fixture-topic.md' "$CORE" > x && mv x "$CORE"; checkpy
check 'a topic file without a trigger index row fails' "$status" 1
has 'it says the rules would never load' "$out" "$TOPIC: no trigger index row"
revert

python3 - "$CORE" <<'PY'
import sys
p = sys.argv[1]; t = open(p).read()
open(p, "w").write(t.replace("## 2. Rules for every mode\n", "## 2. Rules for every mode\n\nAlways read `references/learned/fixture-topic.md` first.\n", 1))
PY
checkpy
check 'naming a topic file outside its index row fails' "$status" 1
has 'it says that loads it for every task' "$out" 'names references/learned/fixture-topic.md outside its trigger index row'
revert

printf -- '| `references/learned/fixture-topic.md` | do anything |\n' > x
sed '/^| `references\/learned\/other-topic.md`/r x' "$CORE" > y && mv y "$CORE" && rm x; checkpy
check 'a second index row for one topic fails' "$status" 1
has 'it names the second row' "$out" 'references/learned/fixture-topic.md has a second trigger index row'
revert

rm "$OTHER"; checkpy
check 'an index row naming a missing topic file fails' "$status" 1
has 'it names the missing file' "$out" 'points at missing references/learned/other-topic.md'
revert

line "$TOPIC" L-001 "$CORE_RULE"; checkpy
check 'one id in the core and a topic file fails' "$status" 1
has 'it names both files' "$out" "L-001 appears twice ($CORE and $TOPIC)"
revert

printf 'Not a rule line.\n' >> "$TOPIC"; checkpy
check 'a malformed line in a topic file fails' "$status" 1
has 'it names the topic file' "$out" "$TOPIC: line"
revert

grep -v '^<!-- learned-rules' "$TOPIC" > x && mv x "$TOPIC"; checkpy
check 'a topic file without the marker fails' "$status" 1
revert

# --- the eval runner: a topic file reaches only the scenario its rule guards ---------
cat > "$T/prompt.py" <<'PY'
import importlib.util, json, pathlib, sys
root = pathlib.Path(sys.argv[1])
spec = importlib.util.spec_from_file_location("run_evals", root / "scripts" / "run-evals.py")
ev = importlib.util.module_from_spec(spec)
spec.loader.exec_module(ev)
print(ev.worker_prompt(json.loads((root / "evals" / "scenarios" / f"{sys.argv[2]}.json").read_text())))
PY
p=$(python3 "$T/prompt.py" "$R" L-010)
has 'the scenario of a scoped rule sees that rule' "$p" "$SCOPED_RULE"
has 'it is shown as the topic file the index names' "$p" 'topic-reference path="references/learned/fixture-topic.md"'
lacks 'it sees no other topic file' "$p" "$OTHER_RULE"
has 'it still sees the rules in the core skill' "$p" "$CORE_RULE"
p=$(python3 "$T/prompt.py" "$R" core-fixture-unrelated)
has 'an unrelated scenario sees the trigger index' "$p" '| `references/learned/fixture-topic.md` | edit a shared fixture |'
lacks 'an unrelated scenario loads no scoped rule' "$p" "$SCOPED_RULE"
lacks 'nor the rules of another topic' "$p" "$OTHER_RULE"
has 'a rule in the core skill stays visible to an unrelated scenario' "$p" "$CORE_RULE"

# The shipped repository: every learned-rule scenario sees its own rule line,
# and no core scenario sees a rule that lives in a topic file.
shipped=''
for f in "$SRC"/evals/scenarios/*.json; do
  id=$(basename "$f" .json)
  p=$(python3 "$T/prompt.py" "$SRC" "$id")
  case $id in
    L-[0-9][0-9][0-9])
      want=$(grep -h "^- \*\*$id\*\* " "$SRC/skills/alter/SKILL.md" "$SRC"/skills/alter/references/learned/*.md)
      case $p in *"$want"*) [ -n "$want" ] || shipped="$shipped $id" ;; *) shipped="$shipped $id" ;; esac ;;
    *)
      while IFS= read -r want; do
        [ -z "$want" ] || case $p in *"$want"*) shipped="$shipped $id" ;; esac
      done <<EOF
$(grep -h '^- \*\*L-' "$SRC"/skills/alter/references/learned/*.md)
EOF
      ;;
  esac
done
check 'every shipped learned-rule scenario sees its rule; no core scenario sees a scoped one' "$shipped" ''
finish
