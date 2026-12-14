#!/usr/bin/env bash
# install.sh - links, pinned packs, idempotence, read-only verify with exit codes,
# foreign-link refusal, no command on PATH, and an uninstall that removes only
# the exact links this checkout installed.
# shellcheck source=tests/fixture.bash
. "$(dirname "${BASH_SOURCE[0]}")/fixture.bash"
R="$T/alter"
copy_repo "$R" || exit 1

# A pinned pack, pre-cloned at its pin as an earlier install would leave it.
P="$T/seed-pack"
mkdir -p "$P/skills/demo" "$P/references"
printf -- '---\nname: demo\ndescription: fixture\n---\nRead ../../references/x.md\n' > "$P/skills/demo/SKILL.md"
printf 'refs\n' > "$P/references/x.md"
git init -q -b main "$P" && git -C "$P" add -A && git -C "$P" commit -qm seed
sha=$(git -C "$P" rev-parse HEAD)
CACHE="$HOME/.local/share/alter-agent/skills-src"
git clone -q "$P" "$CACHE/addyosmani-agent-skills"
printf 'fixture:demo\taddyosmani/agent-skills\t%s\tskills/demo\tdemo\n' "$sha" > "$R/skills/external.lock"
git -C "$R" commit -qam 'fixture lock'

out=$("$R/install.sh" --verify 2>&1); status=$?
check 'fresh verify exits 1 on drift' "$status" 1
check 'fresh verify writes nothing' "$([ -e "$HOME/.agents" ] && echo yes || echo no)" no

out=$("$R/install.sh" 2>&1); status=$?
check 'install succeeds' "$status" 0
check 'alter skill linked' "$(cd -P "$HOME/.agents/skills/alter" && pwd -P)" "$R/skills/alter"
check 'qa-acceptance linked' "$(cd -P "$HOME/.agents/skills/qa-acceptance" && pwd -P)" "$R/skills/qa-acceptance"
check 'pinned pack skill linked' "$(tail -1 "$HOME/.agents/skills/demo/SKILL.md")" 'Read ../../references/x.md'
check 'pack references resolve from the shared root' "$(cat "$HOME/.agents/skills/demo/../../references/x.md")" refs
check 'nothing is put on PATH' "$([ -e "$HOME/.local/bin/alter" ] || [ -L "$HOME/.local/bin/alter" ] && echo present || echo absent)" absent
check 'the task wrapper works through the skill link' "$("$HOME/.agents/skills/alter/scripts/lesson" next-id)" L-001
# The skill link carries every topic file the installed trigger index names.
idx=$(sed -n 's/^| `\(references\/learned\/[a-z0-9-]*\.md\)` | .*/\1/p' "$HOME/.agents/skills/alter/SKILL.md")
missing=''
for ref in $idx; do grep -q '^<!-- learned-rules' "$HOME/.agents/skills/alter/$ref" 2>/dev/null || missing="$missing $ref"; done
check 'the installed core skill has a trigger index' "$([ -n "$idx" ] && echo yes || echo no)" yes
check 'every indexed topic file is readable through the skill link' "$missing" ''

check 'second install changes nothing' "$("$R/install.sh" 2>&1 | tail -1)" 'install: 0 change(s), 0 failure(s)'
out=$("$R/install.sh" --verify 2>&1); status=$?
check 'clean verify exits 0' "$status" 0
check 'clean verify reports no drift' "$(printf '%s' "$out" | tail -1)" 'verify: 0 drift item(s), 0 failure(s)'

rm "$HOME/.agents/skills/alter"
out=$("$R/install.sh" --verify 2>&1); status=$?
check 'a missing link is drift with exit 1' "$status" 1
has 'drift names the link' "$out" "DRIFT   link $HOME/.agents/skills/alter"
"$R/install.sh" >/dev/null 2>&1

rm "$HOME/.agents/skills/qa-acceptance" && ln -s "$T/elsewhere" "$HOME/.agents/skills/qa-acceptance"
out=$("$R/install.sh" 2>&1); status=$?
check 'a foreign link fails the install' "$status" 1
check 'the foreign link is left untouched' "$(readlink "$HOME/.agents/skills/qa-acceptance")" "$T/elsewhere"

rm "$HOME/.agents/skills/qa-acceptance" && "$R/install.sh" >/dev/null 2>&1

# --- a name alter needs, taken by something else, is never reported as installed ----
rm "$HOME/.agents/skills/alter" && mkdir "$HOME/.agents/skills/alter"
out=$("$R/install.sh" --verify 2>&1); status=$?
check 'verify fails when a directory occupies the alter skill name' "$status" 1
has 'verify names the occupied entry' "$out" "$HOME/.agents/skills/alter exists and is not one of ours"
out=$("$R/install.sh" 2>&1); status=$?
check 'install fails too, instead of warning' "$status" 1
check 'the occupying entry is left as it is' "$([ -d "$HOME/.agents/skills/alter" ] && [ ! -L "$HOME/.agents/skills/alter" ] && echo kept)" kept
rmdir "$HOME/.agents/skills/alter" && "$R/install.sh" >/dev/null 2>&1

# --- an earlier alter's pack links are handed over, exactly -------------------------
LEGACY="$HOME/.local/share/alter/skills-src"
git clone -q "$P" "$LEGACY/addyosmani-agent-skills"
printf 'personal tool\n' > "$HOME/.local/share/alter/tool.py"
rm "$HOME/.agents/skills/demo" "$HOME/.agents/references"
ln -s "$LEGACY/addyosmani-agent-skills/skills/demo" "$HOME/.agents/skills/demo"
ln -s "$LEGACY/addyosmani-agent-skills/references" "$HOME/.agents/references"
ln -s "$LEGACY/addyosmani-agent-skills/skills/demo" "$HOME/.agents/skills/legacy-alias"
out=$("$R/install.sh" --verify 2>&1); status=$?
check 'verify reports the earlier links as drift' "$status:$(printf '%s' "$out" | grep -c 'hand over')" 1:2
mv "$CACHE/addyosmani-agent-skills" "$T/parked-pack"
out=$("$R/install.sh" 2>&1); status=$?
check 'without the new pack copy the handover does not happen' "$status:$(readlink "$HOME/.agents/skills/demo")" "1:$LEGACY/addyosmani-agent-skills/skills/demo"
mv "$T/parked-pack" "$CACHE/addyosmani-agent-skills"
mv "$CACHE/addyosmani-agent-skills" "$T/parked-pack"
mkdir -p "$T/other-pack/skills/demo" "$T/other-pack/references"
printf -- '---\nname: demo\ndescription: other\n---\nother\n' > "$T/other-pack/skills/demo/SKILL.md" && printf 'other\n' > "$T/other-pack/references/x.md"
git init -q -b main "$T/other-pack" && git -C "$T/other-pack" add -A && git -C "$T/other-pack" commit -qm other
git clone -q "$T/other-pack" "$CACHE/addyosmani-agent-skills"
out=$("$R/install.sh" 2>&1); status=$?
check 'a pack that cannot reach its pinned commit takes over no link' \
  "$status:$(readlink "$HOME/.agents/skills/demo"):$(readlink "$HOME/.agents/references")" \
  "1:$LEGACY/addyosmani-agent-skills/skills/demo:$LEGACY/addyosmani-agent-skills/references"
has 'the failure names the unpinned pack' "$out" 'is not at its pinned commit'
rm -rf "$CACHE/addyosmani-agent-skills" && mv "$T/parked-pack" "$CACHE/addyosmani-agent-skills"
cat > "$T/stubs/ln" <<'SH'
#!/bin/sh
if [ "$#" -eq 3 ] && [ "$3" = "$LN_FAIL_ONCE" ] && [ ! -e "$LN_FAIL_ONCE_FLAG" ]; then : > "$LN_FAIL_ONCE_FLAG"; exit 1; fi
exec /bin/ln "$@"
SH
chmod +x "$T/stubs/ln"
out=$(LN_FAIL_ONCE="$HOME/.agents/skills/demo" LN_FAIL_ONCE_FLAG="$T/ln-failed" "$R/install.sh" 2>&1); status=$?
check 'a relink that fails puts the earlier link back exactly' "$status:$(readlink "$HOME/.agents/skills/demo")" "1:$LEGACY/addyosmani-agent-skills/skills/demo"
has 'the put-back is reported' "$out" 'put back'
rm -f "$T/stubs/ln"
out=$("$R/install.sh" 2>&1); status=$?
check 'the handover succeeds once the new copy exists' "$status" 0
check 'the earlier pack link now points into the new cache' "$(cd -P "$HOME/.agents/skills/demo" && pwd -P)" "$CACHE/addyosmani-agent-skills/skills/demo"
check 'the earlier references link is handed over too' "$(cd -P "$HOME/.agents/references" && pwd -P)" "$CACHE/addyosmani-agent-skills/references"
check 'a personal alias into the earlier cache stays' "$(readlink "$HOME/.agents/skills/legacy-alias")" "$LEGACY/addyosmani-agent-skills/skills/demo"
check 'nothing in the earlier directory is touched' "$(cat "$HOME/.local/share/alter/tool.py"; [ -f "$LEGACY/addyosmani-agent-skills/skills/demo/SKILL.md" ] && echo cache-kept)" "personal tool
cache-kept"
has 'the unused earlier cache is reported, not removed' "$out" 'an earlier alter'"'"'s pack cache) is no longer used'
mkdir -p "$HOME/.local/state/alter/observations"
has 'earlier observations are pointed at the attended import' "$("$R/install.sh" 2>&1)" 'lesson import'
check 'verify is clean after the handover' "$("$R/install.sh" --verify 2>&1 | tail -1)" 'verify: 0 drift item(s), 0 failure(s)'
mv "$CACHE/addyosmani-agent-skills/references" "$T/refs-away"
out=$("$R/install.sh" --verify 2>&1); status=$?
check 'verify fails when the pinned pack lost a required directory' "$status" 1
has 'it names the changed pack' "$out" 'has local changes'
mv "$T/refs-away" "$CACHE/addyosmani-agent-skills/references"
# A cache with local work is refused with one remedy that keeps all of it
# before anything is replaced. Each case below follows the printed commands
# exactly, then checks that the next install is clean and that the kept
# checkout - found as the one new entry under the cache's skills-kept
# directory, whatever spaces its path holds - still holds the work: an
# untracked file (also with status.showUntrackedFiles=no), a same-path
# replacement of a tracked file removed from the index, a staged addition, an
# unstaged edit, and a cache under a path with spaces, $ and a quote. A fresh
# clone comes from the fixture pack through a file:// insteadOf.
printf '[url "file://%s"]\n\tinsteadOf = https://github.com/addyosmani/agent-skills.git\n' "$P" > "$T/gitconfig"
export GIT_CONFIG_GLOBAL="$T/gitconfig"
PACK="$CACHE/addyosmani-agent-skills"
KEPT_ROOT="$HOME/.local/share/alter-agent/skills-kept"
follow() { # <what> <kept root> -> runs the printed remedy, then install; the kept checkout goes to $T/kept-path
  local out cmd before after new
  out=$("$R/install.sh" --verify 2>&1) && { bad "$1: verify should refuse the cache"; return 1; }
  printf '%s\n' "$out" > "$T/last-refusal"
  cmd=$(printf '%s\n' "$out" | sed -n 's/.*moving the whole checkout out of the cache: \(mkdir -p .*\); then run \.\/install\.sh (not --verify).*/\1/p')
  [ -n "$cmd" ] || { bad "$1: the report names no remedy: $out"; return 1; }
  before=$(ls -1 "$2" 2>/dev/null)
  eval "$cmd" || { bad "$1: the printed remedy failed: $cmd"; return 1; }
  after=$(ls -1 "$2" 2>/dev/null)
  new=$(printf '%s\n' "$after" | grep -vxF "$before")
  check "$1: the remedy made exactly one kept checkout" "$(printf '%s\n' "$new" | grep -c .)" 1
  "$R/install.sh" > /dev/null 2>&1
  check "$1: after the remedy, verify is clean" "$("$R/install.sh" --verify 2>&1 | tail -1)" 'verify: 0 drift item(s), 0 failure(s)'
  printf '%s\n' "$2/$new" > "$T/kept-path"
}
git -C "$PACK" config status.showUntrackedFiles no
printf 'mine\n' > "$PACK/skills/demo/.DS_Store"
out=$("$R/install.sh" --verify 2>&1)
hint=$(printf '%s\n' "$out" | sed -n 's/.*(\(git -C .* status --short --untracked-files=normal\) lists them).*/\1/p')
check 'the inspection command the report names lists the untracked file, whatever the setting' "$(eval "$hint" 2>&1)" '?? skills/demo/.DS_Store'
follow 'an untracked file hidden by status.showUntrackedFiles=no' "$KEPT_ROOT"
kept=$(cat "$T/kept-path")
check 'the kept checkout still has the untracked file' "$(cat "$kept/skills/demo/.DS_Store" 2>&1)" mine
git -C "$PACK" rm -q --cached references/x.md && printf 'my replacement\n' > "$PACK/references/x.md"
follow 'a same-path replacement of a file removed from the index' "$KEPT_ROOT"
kept=$(cat "$T/kept-path")
check 'the kept checkout still has the replacement and the staged removal' \
  "$(cat "$kept/references/x.md"):$(git -C "$kept" status --porcelain --untracked-files=normal | LC_ALL=C sort | tr '\n' ' ')" 'my replacement:?? references/ D  references/x.md '
printf 'new skill draft\n' > "$PACK/skills/demo/new.md" && git -C "$PACK" add skills/demo/new.md
follow 'a staged addition' "$KEPT_ROOT"
kept=$(cat "$T/kept-path")
check 'the kept checkout still has the staged addition' "$(git -C "$kept" diff --cached --name-only):$(cat "$kept/skills/demo/new.md")" 'skills/demo/new.md:new skill draft'
printf 'my draft\n' >> "$PACK/skills/demo/SKILL.md"
follow 'an unstaged edit' "$KEPT_ROOT"
kept=$(cat "$T/kept-path")
check 'the kept checkout still has the edit' "$(tail -1 "$kept/skills/demo/SKILL.md")" 'my draft'
check 'the fresh cache is at the pin' "$(git -C "$PACK" rev-parse HEAD)" "$sha"
ODD="$T/odd \$dir 'x'"
mkdir -p "$ODD"
export ALTER_SKILL_CACHE="$ODD/skills-src" ALTER_SKILLS_ROOT="$ODD/skills"
"$R/install.sh" > /dev/null 2>&1
check 'a cache under a path with spaces, $ and a quote installs clean' "$("$R/install.sh" --verify 2>&1 | tail -1)" 'verify: 0 drift item(s), 0 failure(s)'
printf 'mine\n' > "$ODD/skills-src/addyosmani-agent-skills/draft.md"
follow 'a cache under a path with spaces, $ and a quote' "$ODD/skills-kept"
kept=$(cat "$T/kept-path")
check 'the kept checkout under that path still has the draft' "$(cat "$kept/draft.md" 2>&1)" mine
unset ALTER_SKILL_CACHE ALTER_SKILLS_ROOT
# A pin change never moves a cache with local changes, and never hands a link to it.
printf 'notes\n' > "$P/NOTES.md" && git -C "$P" add -A && git -C "$P" commit -qm 'pack: notes'
sha2=$(git -C "$P" rev-parse HEAD)
printf 'fixture:demo\taddyosmani/agent-skills\t%s\tskills/demo\tdemo\n' "$sha2" > "$R/skills/external.lock" && git -C "$R" commit -qam 'fixture: new pin'
printf 'local draft\n' >> "$CACHE/addyosmani-agent-skills/skills/demo/SKILL.md"
rm "$HOME/.agents/skills/demo" && ln -s "$LEGACY/addyosmani-agent-skills/skills/demo" "$HOME/.agents/skills/demo"
out=$("$R/install.sh" 2>&1); status=$?
check 'a pin change over a cache with local changes fails and moves nothing' \
  "$status:$(git -C "$CACHE/addyosmani-agent-skills" rev-parse HEAD):$(readlink "$HOME/.agents/skills/demo")" \
  "1:$sha:$LEGACY/addyosmani-agent-skills/skills/demo"
check 'the local change is kept' "$(tail -1 "$CACHE/addyosmani-agent-skills/skills/demo/SKILL.md")" 'local draft'
git -C "$CACHE/addyosmani-agent-skills" checkout -q -- .
out=$("$R/install.sh" 2>&1); status=$?
check 'once clean, the pin moves and the link is handed over' \
  "$status:$(git -C "$CACHE/addyosmani-agent-skills" rev-parse HEAD):$(cd -P "$HOME/.agents/skills/demo" && pwd -P)" \
  "0:$sha2:$CACHE/addyosmani-agent-skills/skills/demo"
# A clean pinned commit without the references the pack needs is not installed as complete.
git -C "$P" rm -rq references && git -C "$P" commit -qm 'pack: no references'
sha3=$(git -C "$P" rev-parse HEAD)
printf 'fixture:demo\taddyosmani/agent-skills\t%s\tskills/demo\tdemo\n' "$sha3" > "$R/skills/external.lock" && git -C "$R" commit -qam 'fixture: pin without references'
out=$("$R/install.sh" 2>&1); status=$?
check 'a pinned pack without its references fails the install' "$status" 1
has 'it names the missing references' "$out" 'references missing'
out=$("$R/install.sh" --verify 2>&1); check 'and fails verify' "$?" 1
printf 'fixture:demo\taddyosmani/agent-skills\t%s\tskills/demo\tdemo\n' "$sha2" > "$R/skills/external.lock" && git -C "$R" commit -qam 'fixture: pin back'
"$R/install.sh" >/dev/null 2>&1
check 'back on a complete pin, verify is clean' "$("$R/install.sh" --verify 2>&1 | tail -1)" 'verify: 0 drift item(s), 0 failure(s)'
rm "$HOME/.agents/skills/legacy-alias"

# --- alter update: fast-forward, then install and verify ---------------------------
git clone -q --bare "$R" "$T/origin.git"
git -C "$R" remote add origin "$T/origin.git" && git -C "$R" fetch -q origin && git -C "$R" branch -q -u origin/main
git clone -q "$T/origin.git" "$T/other"
printf '\nA new line from another machine.\n' >> "$T/other/skills/alter/references/build.md"
git -C "$T/other" commit -qam 'upstream change' && git -C "$T/other" push -q origin main
out=$("$R/bin/alter" update 2>&1); status=$?
check 'alter update succeeds' "$status" 0
check 'alter update fast-forwards to the remote tip' "$(git -C "$R" rev-parse HEAD)" "$(git -C "$T/origin.git" rev-parse main)"
has 'alter update reconciles and verifies' "$out" 'alter update complete'
printf 'local edit\n' >> "$R/README.md"
out=$("$R/bin/alter" update 2>&1); status=$?
check 'alter update refuses a dirty checkout' "$status" 1
has 'refusal names local changes' "$out" 'local changes'
git -C "$R" checkout -q README.md

# --- an old launcher link is retired only when it is ours ------------------------------
mkdir -p "$HOME/.local/bin"
ln -s "$R/bin/alter" "$HOME/.local/bin/alter"
out=$("$R/install.sh" --verify 2>&1); check 'an old launcher link of ours is drift' "$?" 1
"$R/install.sh" >/dev/null 2>&1
check 'our old launcher link is removed' "$([ -L "$HOME/.local/bin/alter" ] && echo kept || echo removed)" removed
printf '#!/bin/sh\necho codex-alter\n' > "$T/codex-alter" && chmod +x "$T/codex-alter"
ln -s "$T/codex-alter" "$HOME/.local/bin/alter"
"$R/install.sh" >/dev/null 2>&1; status=$?
check 'another tool named alter does not fail the install' "$status" 0
check 'another tool named alter is never touched' "$("$HOME/.local/bin/alter")" codex-alter
check 'pack links resolve into alter-agent'"'"'s own cache' "$(cd -P "$HOME/.agents/skills/demo" && pwd -P)" "$CACHE/addyosmani-agent-skills/skills/demo"
ln -s "$R/skills/alter/scripts/lesson" "$HOME/.local/bin/lesson-alias"
mkdir -p "$T/bin2" && ln -s "$R/skills/alter/scripts/lesson" "$T/bin2/alter"
out=$(ALTER_BIN_DIR="$T/bin2" "$R/install.sh" 2>&1)
check 'a launcher-named link into the checkout that is not bin/alter is left alone' "$(readlink "$T/bin2/alter")" "$R/skills/alter/scripts/lesson"

# --- uninstall removes exactly what this checkout owns --------------------------------
ln -s "$T/elsewhere" "$HOME/.agents/skills/foreign"
ln -s "$CACHE/addyosmani-agent-skills/skills/demo" "$HOME/.agents/skills/my-demo"
ln -s "$R/skills/alter" "$HOME/.agents/skills/my-alter"
"$R/install.sh" --uninstall > "$T/uninstall.out" 2>&1; status=$?
check 'uninstall succeeds' "$status" 0
check 'uninstall removes the skill links' "$([ -L "$HOME/.agents/skills/alter" ] || [ -L "$HOME/.agents/skills/demo" ] && echo kept || echo removed)" removed
check 'uninstall removes the pack references link' "$([ -L "$HOME/.agents/references" ] && echo kept || echo removed)" removed
check 'uninstall leaves foreign links' "$(readlink "$HOME/.agents/skills/foreign")" "$T/elsewhere"
check 'uninstall leaves a personal alias into the pack cache' "$(readlink "$HOME/.agents/skills/my-demo")" "$CACHE/addyosmani-agent-skills/skills/demo"
check 'uninstall leaves a personal alias into the checkout' "$(readlink "$HOME/.agents/skills/my-alter")" "$R/skills/alter"
check 'uninstall leaves another tool named alter' "$("$HOME/.local/bin/alter")" codex-alter
check 'uninstall leaves other links into the checkout' "$(readlink "$HOME/.local/bin/lesson-alias")" "$R/skills/alter/scripts/lesson"
ALTER_BIN_DIR="$T/bin2" "$R/install.sh" --uninstall >/dev/null 2>&1
check 'uninstall removes a launcher link only when it is exactly bin/alter' "$(readlink "$T/bin2/alter")" "$R/skills/alter/scripts/lesson"

check 'unknown argument is refused' "$("$R/install.sh" --bogus >/dev/null 2>&1; echo $?)" 2
finish
