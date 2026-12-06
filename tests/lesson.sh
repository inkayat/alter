#!/usr/bin/env bash
# lesson.sh - `alter lesson` counting: GitHub-issue store (fake gh), local
# fallback, distinct-task threshold, irreversible fast path, reopen on recurrence.
# shellcheck source=tests/fixture.bash
. "$(dirname "${BASH_SOURCE[0]}")/fixture.bash"
A="$SRC/bin/alter"
export ALTER_LESSON_REPO=o/r

# --- validation ------------------------------------------------------------------
out=$("$A" lesson note "x" --task t1 --evidence e 2>&1); check 'note without --class is refused' "$?" 1
has 'refusal names --class' "$out" '--class'
out=$("$A" lesson note "x" --class Bad_Slug --task t1 --evidence e 2>&1); check 'non-kebab slug is refused' "$?" 1
out=$("$A" lesson note "x" --class ok-slug --evidence e 2>&1); check 'note without --task is refused' "$?" 1
out=$("$A" lesson note "x" --class ok-slug --task t1 2>&1); check 'note without --evidence is refused' "$?" 1

# --- GitHub-issue store --------------------------------------------------------
make_fake_gh
out=$("$A" lesson note "reviewer finds untested error path" --class untested-error-path --task t1 --evidence "QA found a 500 on empty input" 2>&1)
check 'first note succeeds' "$?" 0
has 'first note opens an observation issue' "$out" 'new observation o/r#1'
has 'one task is below the threshold' "$out" 'threshold: not yet (1/2)'
check 'issue title carries the slug' "$(jq -r .title "$GHS/issues/1.json")" '[obs:untested-error-path] reviewer finds untested error path'
check 'issue is labelled' "$(jq -r '.labels[0]' "$GHS/issues/1.json")" alter-observation

out=$("$A" lesson note "same" --class untested-error-path --task t1 --evidence "again" 2>&1)
has 'the same task is never counted twice' "$out" 'already counted'
has 'still below threshold' "$out" 'threshold: not yet (1/2)'
check 'no comment was added for the repeat' "$(jq '.comments | length' "$GHS/issues/1.json")" 0

out=$("$A" lesson note "same" --class untested-error-path --task t2 --evidence "review blocker on null input" 2>&1)
has 'second task adds evidence to the same issue' "$out" 'evidence added to o/r#1'
has 'two distinct tasks reach the threshold' "$out" 'threshold: reached'
check 'no second issue was opened' "$(ls "$GHS/issues" | wc -l | tr -d ' ')" 1

out=$("$A" lesson list 2>&1)
has 'list shows the observation' "$out" '[obs:untested-error-path]'
out=$("$A" lesson show untested-error-path 2>&1)
has 'show prints the url' "$out" 'url: https://github.com/o/r/issues/1'
has 'show prints the evidence' "$out" 'review blocker on null input'
has 'show reports the threshold' "$out" 'threshold: reached'

out=$("$A" lesson note "force-pushed over a teammate branch" --class destructive-push --task t9 --evidence "lost 2 commits" --irreversible 2>&1)
has 'one irreversible instance reaches the threshold' "$out" 'threshold: reached'

jq '.state = "CLOSED"' "$GHS/issues/1.json" > "$T/x" && mv "$T/x" "$GHS/issues/1.json"
out=$("$A" lesson note "same" --class untested-error-path --task t3 --evidence "after the rule merged" 2>&1)
has 'evidence on a closed observation reopens it' "$out" 'reopened as recurred'
check 'reopened issue is open' "$(jq -r .state "$GHS/issues/1.json")" OPEN
has 'reopened issue is labelled recurred' "$(jq -r '.labels | join(",")' "$GHS/issues/1.json")" recurred

out=$("$A" lesson note "x" --class other --task t1 --evidence e --repo 'not a repo' 2>&1); check 'a malformed --repo is refused' "$?" 1

# --- local fallback --------------------------------------------------------------
touch "$GHS/logged-out"
out=$("$A" lesson note "flaky timing test retried" --class retry-until-green --task t1 --evidence "rerun 3x" 2>&1)
has 'without gh auth the note is local only' "$out" 'local only'
has 'local count starts at one' "$out" 'threshold: not yet (1/2)'
out=$("$A" lesson note "x" --class retry-until-green --task t2 --evidence "rerun again" 2>&1)
has 'local store reaches the threshold on a second task' "$out" 'threshold: reached'
check 'local file lives under ALTER_HOME default' \
  "$([ -f "$HOME/.local/state/alter/observations/o_r/retry-until-green.md" ] && echo yes)" yes
has 'local list shows it' "$("$A" lesson list 2>&1)" 'retry-until-green'
has 'local show shows evidence' "$("$A" lesson show retry-until-green 2>&1)" 'rerun again'

# --- next-id ---------------------------------------------------------------------
check 'next id starts at L-001' "$("$A" lesson next-id)" L-001
finish
