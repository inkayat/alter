#!/usr/bin/env bash
# install.sh - links, pinned packs, idempotence, read-only verify with exit codes,
# foreign-link refusal, and the linked `alter` command.
# shellcheck source=tests/fixture.bash
. "$(dirname "${BASH_SOURCE[0]}")/fixture.bash"
R="$T/alter"
copy_repo "$R"

# A pinned pack, pre-cloned at its pin as an earlier install would leave it.
P="$T/seed-pack"
mkdir -p "$P/skills/demo" "$P/references"
printf -- '---\nname: demo\ndescription: fixture\n---\nRead ../../references/x.md\n' > "$P/skills/demo/SKILL.md"
printf 'refs\n' > "$P/references/x.md"
git init -q -b main "$P" && git -C "$P" add -A && git -C "$P" commit -qm seed
sha=$(git -C "$P" rev-parse HEAD)
git clone -q "$P" "$HOME/.local/share/alter/skills-src/addyosmani-agent-skills"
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
check 'alter command linked onto PATH dir' "$("$HOME/.local/bin/alter" lesson next-id)" L-001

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

# --- alter update: fast-forward, then install and verify ---------------------------
git clone -q --bare "$R" "$T/origin.git"
git -C "$R" remote add origin "$T/origin.git" && git -C "$R" fetch -q origin && git -C "$R" branch -q -u origin/main
git clone -q "$T/origin.git" "$T/other"
printf '\nA new line from another machine.\n' >> "$T/other/skills/alter/references/build.md"
git -C "$T/other" commit -qam 'upstream change' && git -C "$T/other" push -q origin main
out=$("$HOME/.local/bin/alter" update 2>&1); status=$?
check 'alter update succeeds' "$status" 0
check 'alter update fast-forwards to the remote tip' "$(git -C "$R" rev-parse HEAD)" "$(git -C "$T/origin.git" rev-parse main)"
has 'alter update reconciles and verifies' "$out" 'alter update complete'
printf 'local edit\n' >> "$R/README.md"
out=$("$HOME/.local/bin/alter" update 2>&1); status=$?
check 'alter update refuses a dirty checkout' "$status" 1
has 'refusal names local changes' "$out" 'local changes'
git -C "$R" checkout -q README.md

check 'unknown argument is refused' "$("$R/install.sh" --bogus >/dev/null 2>&1; echo $?)" 2
finish
