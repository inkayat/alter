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
out=$("$A" lesson note "force-pushed over a teammate branch" --class destructive-push --task t9 --evidence "lost 2 commits" --irreversible 2>&1)
has 'one irreversible instance reaches the threshold' "$out" 'threshold: reached'
out=$("$A" lesson note "brief guessed the repo" --repo local/captain --class wrong-repo --task t1 --evidence e 2>&1)
check 'a namespace keeps its own files' "$([ -f "$HOME/.local/state/alter-agent/observations/local_captain/wrong-repo.md" ] && echo yes)" yes
out=$("$A" lesson note "diff of <old> and <new>" --class bracket-text --task t1 --evidence "compared <old> and <new> output" 2>&1)
has 'stored evidence keeps the words without angle brackets' "$(cat "$HOME/.local/state/alter-agent/observations/o_r/bracket-text.md")" 'compared old and new output'
lacks 'stored text keeps no angle bracket outside the markers' "$(grep -v '^<!-- ' "$HOME/.local/state/alter-agent/observations/o_r/bracket-text.md")" '<'
out=$("$A" lesson note "log parsing" --class log-mention --task t1 --evidence "the log line said irreversible=yes" 2>&1)
has 'only the opening header can mark an observation irreversible' "$out" 'threshold: not yet (1/2)'

# --- shared store: opt-in, trusted authors only ------------------------------------
out=$("$A" lesson note "reviewer finds untested error path" --class untested-error-path --task t1 --evidence "QA found a 500" --shared 2>&1)
has 'shared mode opens an issue' "$out" 'new observation o/r#1'
check 'the issue carries the slug' "$(jq -r .title "$GHS/issues/1.json")" '[obs:untested-error-path] reviewer finds untested error path'
GH_FAKE_USER=mallory "$A" lesson note "x" --class untested-error-path --task evil1 --evidence "fake" --shared >/dev/null 2>&1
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
check 'a created issue outside the trusted set is an error, not a count' "$?" 1
has 'that error names the trusted set' "$out" 'ALTER_LESSON_TRUSTED'
jq '.state = "CLOSED"' "$GHS/issues/1.json" > "$T/x" && mv "$T/x" "$GHS/issues/1.json"
out=$("$A" lesson note "x" --class untested-error-path --task t3 --evidence "after the rule merged" --shared 2>&1)
has 'evidence on a closed observation reopens it' "$out" 'reopened as recurred'
touch "$GHS/logged-out"
out=$("$A" lesson note "x" --class y --task t1 --evidence e --shared 2>&1); check 'shared mode without gh fails instead of falling back' "$?" 1
has 'the refusal says how to record locally' "$out" 'drop --shared'

check 'next id starts at L-001' "$("$A" lesson next-id)" L-001
finish
