#!/usr/bin/env bash
# lesson.sh - `alter lesson` counting: local store by default, the distinct-task
# threshold, the irreversible fast path, the local-only task wrapper, stored text
# that cannot count, and the opt-in shared store (fake gh) where only trusted
# authors count and a failed GitHub call is an error.
# shellcheck source=tests/fixture.bash
. "$(dirname "${BASH_SOURCE[0]}")/fixture.bash"
A="$SRC/bin/alter"
W="$SRC/skills/alter/scripts/lesson"
export ALTER_LESSON_REPO=o/r

# --- validation ------------------------------------------------------------------
out=$("$A" lesson note "x" --task t1 --evidence e 2>&1); check 'note without --class is refused' "$?" 1
has 'refusal names --class' "$out" '--class'
out=$("$A" lesson note "x" --class Bad_Slug --task t1 --evidence e 2>&1); check 'non-kebab slug is refused' "$?" 1
out=$("$A" lesson note "x" --class ok-slug --evidence e 2>&1); check 'note without --task is refused' "$?" 1
out=$("$A" lesson note "x" --class ok-slug --task t1 2>&1); check 'note without --evidence is refused' "$?" 1
out=$("$A" lesson note "x" --class other --task t1 --evidence e --repo 'not a repo' 2>&1); check 'a malformed --repo is refused' "$?" 1

# --- local by default, even with a signed-in gh ------------------------------------
make_fake_gh
out=$("$A" lesson note "flaky timing test retried" --class retry-until-green --task t1 --evidence "rerun 3x" 2>&1)
has 'the default store is local' "$out" 'local to this machine'
has 'local count starts at one' "$out" 'threshold: not yet (1/2)'
check 'nothing reached GitHub' "$(cat "$GHS/calls.log" 2>/dev/null)" ''
out=$(ALTER_LESSON_SHARED=1 "$A" lesson note "inherited switch" --class env-switch --task t1 --evidence "an exported variable" 2>&1)
has 'an inherited environment variable never selects the shared store' "$out" 'local to this machine'
check 'still nothing reached GitHub' "$(cat "$GHS/calls.log" 2>/dev/null)" ''
out=$("$W" note "x" --class env-switch --task t2 --evidence e --shared 2>&1); check 'the task wrapper refuses --shared' "$?" 1
has 'the wrapper refusal says it is local only' "$out" 'locally only'
out=$(ALTER_LESSON_LOCAL=1 "$A" lesson list --shared 2>&1); check 'ALTER_LESSON_LOCAL=1 refuses --shared' "$?" 1
check 'a refused --shared reaches no GitHub' "$(cat "$GHS/calls.log" 2>/dev/null)" ''
out=$("$A" lesson note "x" --class retry-until-green --task t1 --evidence "again" 2>&1)
has 'the same task is never counted twice' "$out" 'already counted'
out=$("$W" note "x" --class retry-until-green --task t2 --evidence "rerun again" 2>&1)
has 'the task wrapper reaches the same store and the threshold' "$out" 'threshold: reached'
check 'local file lives under ALTER_HOME default' \
  "$([ -f "$HOME/.local/state/alter-agent/observations/o_r/retry-until-green.md" ] && echo yes)" yes
file="$HOME/.local/state/alter-agent/observations/o_r/retry-until-green.md"
lacks 'evidence entries carry no host name' "$(cat "$file")" "$(hostname -s)"
has 'local list shows it' "$("$W" list 2>&1)" 'retry-until-green'
has 'local show shows evidence' "$("$W" show retry-until-green 2>&1)" 'rerun again'
has 'show --task says when this task is counted' "$("$W" show retry-until-green --task t2 2>&1)" 'this task: counted'
out=$("$W" show retry-until-green --task t7 2>&1)
has 'show --task says when this task is not counted' "$out" 'this task: not counted'
check 'the threshold stays the last line' "$(printf '%s\n' "$out" | tail -n 1)" 'threshold: reached - ask the orchestrator for a learn task on this slug'
chmod 000 "$file"
out=$("$W" show retry-until-green 2>&1); check 'an unreadable observation fails show instead of counting zero' "$?" 1
has 'the failure names the file' "$out" 'cannot read'
out=$("$W" list 2>&1); check 'an unreadable observation fails list' "$?" 1
chmod 644 "$file"
out=$("$A" lesson note "force-pushed over a teammate branch" --class destructive-push --task t9 --evidence "lost 2 commits" --irreversible 2>&1)
has 'one irreversible instance reaches the threshold' "$out" 'threshold: reached'
out=$("$A" lesson note "brief guessed the repo" --repo local/captain --class wrong-repo --task t1 --evidence e 2>&1)
check 'a namespace keeps its own files' "$([ -f "$HOME/.local/state/alter-agent/observations/local_captain/wrong-repo.md" ] && echo yes)" yes
out=$("$A" lesson note "diff of <old> and <new>" --class bracket-text --task t1 --evidence "compared <old> and <new> output" 2>&1)
has 'stored evidence keeps the words without angle brackets' "$(cat "$HOME/.local/state/alter-agent/observations/o_r/bracket-text.md")" 'compared old and new output'
lacks 'stored text keeps no angle bracket outside the markers' "$(grep -v '^<!-- ' "$HOME/.local/state/alter-agent/observations/o_r/bracket-text.md")" '<'
out=$("$A" lesson note "log parsing" --class log-mention --task t1 --evidence "the log line said irreversible=yes" 2>&1)
has 'only the opening header can mark an observation irreversible' "$out" 'threshold: not yet (1/2)'

# --- identifiers are whole values ---------------------------------------------------
out=$("$A" lesson note "x" --class "$(printf 'ok-slug\nsecond-line')" --task t1 --evidence e 2>&1); check 'a slug spanning two lines is refused' "$?" 1
out=$("$A" lesson note "x" --class ok-slug --task "$(printf 't1\nt2')" --evidence e 2>&1); check 'a task id spanning two lines is refused' "$?" 1
out=$("$A" lesson note "x" --class ok-slug --task t1 --evidence e --repo '../x' 2>&1); check 'a namespace with a .. component is refused' "$?" 1
out=$("$A" lesson list --repo 'o/..' 2>&1); check 'a namespace ending in .. is refused' "$?" 1
out=$("$A" lesson note "x" --class ok-slug --task "fm.task:1-a_b" --evidence e 2>&1); check 'an ordinary task id with dots, colons and dashes is accepted' "$?" 0

# --- concurrent notes on one observation all count -----------------------------------
for i in 1 2 3 4 5 6 7 8; do "$A" lesson note "parallel runs" --class parallel-class --task "p$i" --evidence "run $i" >/dev/null 2>&1 & done
wait
pfile="$HOME/.local/state/alter-agent/observations/o_r/parallel-class.md"
check 'eight simultaneous notes keep all eight tasks' "$(grep -c '^<!-- alter-evidence task=p[0-9] -->$' "$pfile")" 8
check 'simultaneous notes write one header' "$(grep -c '^<!-- alter-observation ' "$pfile")" 1
check 'no lock is left behind' "$(ls -d "$pfile".lock* 2>/dev/null)" ''
sleep 0 & dead=$!; wait "$dead"
ln -s "$dead" "$pfile.lock"
out=$("$A" lesson note "parallel runs" --class parallel-class --task p9 --evidence "after a crash" 2>&1)
check 'a lock left by a writer that is gone is reclaimed' "$?:$([ -L "$pfile.lock" ] && echo held || echo released)" 0:released
ln -s "$dead" "$pfile.lock" && mkdir "$pfile.lock.reclaim" && touch -t 202001010000 "$pfile.lock.reclaim"
out=$("$A" lesson note "parallel runs" --class parallel-class --task p10 --evidence "after an abandoned reclaim" 2>&1)
check 'an abandoned reclaim does not block writers' "$?:$([ -e "$pfile.lock.reclaim" ] && echo blocked || echo clear)" 0:clear

# --- importing an earlier alter's observations is attended and copies only ------------
old="$T/old-state/observations"
mkdir -p "$old/o_r" "$old/notes"
printf '<!-- alter-observation v1 slug=old-class irreversible=no -->\n# [obs:old-class] carried over\n\n<!-- alter-evidence task=o1 -->\n- one\n<!-- alter-evidence task=o2 -->\n- two\n' > "$old/o_r/old-class.md"
printf 'my own notes\n' > "$old/notes/todo.md"
ln -s "$old/o_r/old-class.md" "$old/o_r/linked-class.md"
cp "$old/o_r/old-class.md" "$T/old-class.before"
out=$("$A" lesson import "$old" 2>&1); status=$?
check 'import succeeds' "$status" 0
has 'import reports what it copied and skipped' "$out" 'import: 1 copied, 0 kept, 2 skipped'
has 'imported counts are live' "$("$W" show old-class 2>&1)" 'threshold: reached'
check 'the original is unchanged' "$(cmp -s "$old/o_r/old-class.md" "$T/old-class.before" && echo same)" same
has 'a second import keeps the copy instead of merging' "$("$A" lesson import "$old" 2>&1)" 'import: 0 copied, 1 kept, 2 skipped'
old2="$T/old-state2/observations"
mkdir -p "$old2/o_r" "$T/elsewhere-ns"
printf '<!-- alter-observation v1 slug=moved-class irreversible=no -->\n# [obs:moved-class] x\n\n<!-- alter-evidence task=m1 -->\n- one\n' > "$old2/o_r/moved-class.md"
printf '<!-- alter-observation v1 slug=via-link irreversible=no -->\n# [obs:via-link] x\n' > "$T/elsewhere-ns/via-link.md"
ln -s "$T/elsewhere-ns" "$old2/linked_ns"
printf '<!-- alter-observation v1 slug=gone-class irreversible=no -->\n# [obs:gone-class] x\n' > "$old2/o_r/gone-class.md"
ln -s "$T/nowhere" "$HOME/.local/state/alter-agent/observations/o_r/gone-class.md"
printf 'partial' > "$HOME/.local/state/alter-agent/observations/o_r/moved-class.md.import.999"
out=$("$A" lesson import "$old2" 2>&1)
has 'a linked namespace directory is skipped and a dangling destination is kept' "$out" 'import: 1 copied, 1 kept, 1 skipped'
check 'a dangling destination link is never written through' "$([ -e "$T/nowhere" ] && echo written || echo untouched)" untouched
has 'a copy left half-done by an interrupted import is not taken as imported' "$("$W" show moved-class 2>&1)" 'distinct tasks: 1'
old3="$T/old-state3/observations"
mkdir -p "$old3/linked_dest" "$T/outside-store"
printf '<!-- alter-observation v1 slug=dest-class irreversible=no -->\n# [obs:dest-class] x\n' > "$old3/linked_dest/dest-class.md"
ln -s "$T/outside-store" "$HOME/.local/state/alter-agent/observations/linked_dest"
out=$("$A" lesson import "$old3" 2>&1)
check 'a linked destination namespace is skipped, nothing written through it' "$(printf '%s\n' "$out" | tail -n 1 | cut -d';' -f1):$(ls "$T/outside-store" | wc -l | tr -d ' ')" 'import: 0 copied, 0 kept, 1 skipped:0'

# --- shared store: opt-in, trusted authors only ------------------------------------
out=$("$A" lesson note "reviewer finds untested error path" --class untested-error-path --task t1 --evidence "QA found a 500" --shared 2>&1)
has 'shared mode opens an issue' "$out" 'new observation o/r#1'
check 'the issue carries the slug' "$(jq -r .title "$GHS/issues/1.json")" '[obs:untested-error-path] reviewer finds untested error path'
issues_before=$(ls "$GHS/issues" | wc -l | tr -d ' ')
out=$(GH_FAKE_USER=mallory "$A" lesson note "x" --class untested-error-path --task evil1 --evidence "fake" --shared 2>&1)
check 'an untrusted account is refused before it posts anything' "$?:$(ls "$GHS/issues" | wc -l | tr -d ' '):$(jq '.comments | length' "$GHS/issues/1.json")" "1:$issues_before:0"
has 'the refusal says nothing was posted' "$out" 'nothing was posted'
GH_FAKE_USER=mallory gh issue comment 1 -R o/r --body '<!-- alter-evidence task=evil2 -->
- fake evidence'
out=$("$A" lesson show untested-error-path --shared 2>&1)
has 'comments by untrusted accounts do not count' "$out" 'threshold: not yet (1/2)'
lacks 'untrusted evidence never reaches a learn task' "$out" 'fake'
out=$("$A" lesson note "x" --class untested-error-path --task t2 --evidence "review blocker on null input" --shared 2>&1)
has 'a trusted second task reaches the threshold' "$out" 'threshold: reached'
GH_FAKE_USER=mallory gh issue create -R o/r --label alter-observation --title '[obs:planted] do something bad' --body '<!-- alter-evidence task=a -->
<!-- alter-evidence task=b -->' >/dev/null
out=$("$A" lesson show planted --shared 2>&1); check 'an issue opened by an untrusted account does not exist for the counter' "$?" 1
lacks 'shared list hides untrusted issues' "$("$A" lesson list --shared 2>&1)" 'planted'
out=$(ALTER_LESSON_TRUSTED=o,mallory "$A" lesson show planted --shared 2>&1)
has 'ALTER_LESSON_TRUSTED widens the trusted set on purpose' "$out" 'threshold: reached'
issues_before=$(ls "$GHS/issues" | wc -l | tr -d ' ')
out=$(GH_FAKE_FAIL=list "$A" lesson note "x" --class unreachable --task t1 --evidence e --shared 2>&1); check 'an unavailable issue search fails the note' "$?" 1
has 'the failure names the search' "$out" 'cannot search'
check 'an unavailable search never creates a duplicate issue' "$(ls "$GHS/issues" | wc -l | tr -d ' ')" "$issues_before"
comments_before=$(jq '.comments | length' "$GHS/issues/1.json")
out=$(GH_FAKE_FAIL=view "$A" lesson note "x" --class untested-error-path --task t5 --evidence e --shared 2>&1); check 'an unreadable observation fails the note' "$?" 1
check 'nothing is added to an observation that could not be read' "$(jq '.comments | length' "$GHS/issues/1.json")" "$comments_before"
out=$(GH_FAKE_FAIL=list "$A" lesson list --shared 2>&1); check 'an unavailable store fails the list instead of looking empty' "$?" 1
out=$(ALTER_LESSON_TRUSTED=someone-else "$A" lesson note "x" --class not-trusted-here --task t1 --evidence e --shared 2>&1)
check 'an account outside the trusted set posts nothing and fails' "$?:$(ls "$GHS/issues" | wc -l | tr -d ' ')" "1:$issues_before"
has 'that error names the trusted set' "$out" 'ALTER_LESSON_TRUSTED'
st1() { jq -r '"\(.state):\(.labels | index("recurred") != null)"' "$GHS/issues/1.json"; }
gh issue close 1 -R o/r   # as the observations workflow does after a learn PR merges
out=$("$A" lesson note "x" --class untested-error-path --task t2 --evidence "again" --shared 2>&1); status=$?
check 'a re-run of a task counted before the close leaves the observation closed' "$status:$(st1)" 0:CLOSED:false
has 'it says the observation stays closed' "$out" 'stays closed'
out=$(GH_FAKE_FAIL=reopen "$A" lesson note "x" --class untested-error-path --task t6 --evidence "seen while closed" --shared 2>&1); status=$?
check 'new evidence on a closed observation that cannot be reopened is a failure' "$status:$(jq -r .state "$GHS/issues/1.json")" 1:CLOSED
has 'the failure says the evidence was added but not reopened' "$out" 'could not be reopened'
lacks 'it never claims a reopen it did not make' "$out" 'reopened as recurred'
comments_before=$(jq '.comments | length' "$GHS/issues/1.json")
out=$("$A" lesson note "x" --class untested-error-path --task t6 --evidence "seen while closed" --shared 2>&1); status=$?
check 'retrying the same task completes the recurrence' "$status:$(st1)" 0:OPEN:true
has 'the retry says it reopened' "$out" 'reopened as recurred'
check 'the retry adds no second evidence entry' "$(jq '.comments | length' "$GHS/issues/1.json")" "$comments_before"
gh issue close 1 -R o/r && jq '.labels -= ["recurred"]' "$GHS/issues/1.json" > "$T/x" && mv "$T/x" "$GHS/issues/1.json"
out=$(GH_FAKE_FAIL=edit "$A" lesson note "x" --class untested-error-path --task t7 --evidence "again after closing" --shared 2>&1); status=$?
check 'a recurrence that cannot be labelled is a failure and is not reopened' "$status:$(st1)" 1:CLOSED:false
has 'that failure names the missing label' "$out" 'could not be labelled recurred'
out=$("$A" lesson note "x" --class untested-error-path --task t7 --evidence "again after closing" --shared 2>&1); status=$?
check 'retrying the same task labels and reopens it' "$status:$(st1)" 0:OPEN:true
jq '.labels -= ["recurred"]' "$GHS/issues/1.json" > "$T/x" && mv "$T/x" "$GHS/issues/1.json"
out=$("$A" lesson note "x" --class untested-error-path --task t8 --evidence "while open" --shared 2>&1); status=$?
check 'new evidence on an open observation is not a recurrence' "$status:$(st1)" 0:OPEN:false
# The observation is closed while a note runs (after its first read, before its
# evidence lands): decided from the issue after the write, it is a recurrence.
touch "$GHS/close-before-comment"
out=$("$A" lesson note "x" --class untested-error-path --task t9 --evidence "while it was being closed" --shared 2>&1); status=$?
check 'evidence that lands after a concurrent close reopens it as recurred' "$status:$(st1)" 0:OPEN:true
has 'it says so' "$out" 'reopened as recurred'
jq '.labels -= ["recurred"]' "$GHS/issues/1.json" > "$T/x" && mv "$T/x" "$GHS/issues/1.json"
# Closing and evidence in the same second: the order cannot be told, so nothing
# is guessed. The issue stays closed and the note says it is incomplete.
touch "$GHS/frozen-clock"
gh issue close 1 -R o/r
out=$("$A" lesson note "x" --class untested-error-path --task t10 --evidence "same second" --shared 2>&1); status=$?
check 'evidence in the same second as the closing leaves it closed and fails' "$status:$(st1)" 1:CLOSED:false
has 'the failure says the order cannot be told and what to do' "$out" 'reopen it by hand if this is a recurrence'
lacks 'it never claims the evidence predates the closing' "$out" 'predates'
comments_before=$(jq '.comments | length' "$GHS/issues/1.json")
out=$("$A" lesson note "x" --class untested-error-path --task t10 --evidence "same second" --shared 2>&1); status=$?
check 'a retry is still incomplete and adds no second entry' "$status:$(st1):$(jq '.comments | length' "$GHS/issues/1.json")" "1:CLOSED:false:$comments_before"
rm -f "$GHS/frozen-clock"
touch "$GHS/logged-out"
out=$("$A" lesson note "x" --class y --task t1 --evidence e --shared 2>&1); check 'shared mode without gh fails instead of falling back' "$?" 1
has 'the refusal says how to record locally' "$out" 'drop --shared'

N="$T/next-id-repo"
copy_repo "$N" || exit 1
check 'next id starts at L-001' "$("$N/bin/alter" lesson next-id)" L-001
printf -- '- **L-001** (eval `L-001`): Run the failing test before changing the code it covers.\n' >> "$N/skills/alter/SKILL.md"
# ID allocation reserves eval filenames even before their contents are ready.
touch "$N/evals/scenarios/L-001.json"
check 'next id follows an existing rule and eval' "$("$N/bin/alter" lesson next-id 2>&1)" L-002
touch "$N/evals/scenarios/L-002.json"
check 'next id follows an eval that is ahead of the rules' "$("$N/bin/alter" lesson next-id 2>&1)" L-003
mkdir -p "$N/skills/alter/references/learned"
printf -- '- **L-004** (eval `L-004`): Rename nothing a published example uses.\n' >> "$N/skills/alter/references/learned/fixture-topic.md"
check 'next id follows a rule that lives only in a topic file' "$("$N/bin/alter" lesson next-id 2>&1)" L-005
out=$("$A" lesson show retry-until-green --repo 2>&1); check 'an option without its value is refused, never a loop' "$?" 1
has 'the refusal names the option' "$out" '--repo needs a value'
finish
