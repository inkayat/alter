# shellcheck shell=bash
# Shared fixture for alter's offline tests. Sourced, never run. Everything lives
# under one temp directory removed on exit: a scrubbed HOME, a copy of this
# repository as a fresh Git root, and stubs. No network, no real gh.
set -u
SRC=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)
T=$(mktemp -d "${TMPDIR:-/tmp}/alter-test.XXXXXX") || exit 1
T=$(cd "$T" && pwd -P)
trap 'rm -rf -- "$T"' EXIT
export HOME="$T/home" TMPDIR="$T/tmp"
unset ALTER_HOME ALTER_LESSON_REPO ALTER_LESSON_LOCAL ALTER_LESSON_SHARED ALTER_LESSON_TRUSTED ALTER_SKILLS_ROOT ALTER_SKILL_CACHE ALTER_BIN_DIR GH_REPO GH_FAKE_FAIL
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_TERMINAL_PROMPT=0 GIT_ALLOW_PROTOCOL=file
export GIT_AUTHOR_NAME=Fixture GIT_AUTHOR_EMAIL=fixture@example.invalid
export GIT_COMMITTER_NAME=Fixture GIT_COMMITTER_EMAIL=fixture@example.invalid
mkdir -p "$HOME" "$TMPDIR" "$T/stubs"
for b in git jq python3 hostname; do
  p=$(command -v "$b") && ln -s "$p" "$T/stubs/$b"
done
export PATH="$T/stubs:/usr/bin:/bin:/usr/sbin:/sbin"

FAILED=0
ok() { printf 'ok   - %s\n' "$1"; }
bad() { printf 'FAIL - %s\n' "$1" >&2; FAILED=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (expected '$3', got '$2')"; fi; }
has() { case $2 in *"$3"*) ok "$1" ;; *) bad "$1 (missing '$3' in: $2)" ;; esac; }
lacks() { case $2 in *"$3"*) bad "$1 (unexpected '$3' in: $2)" ;; *) ok "$1" ;; esac; }
finish() { [ "$FAILED" -eq 0 ] && printf 'PASS\n'; exit "$FAILED"; }

# copy_repo <dest>: a fresh Git root whose lesson IDs belong to the test: the
# core skill and every topic file keep their text through the learned-rules
# marker, and no learned-rule eval is copied.
copy_repo() {
  local f
  mkdir -p "$1" || return 1
  (cd "$SRC" && tar cf - --exclude ./.git .) | (cd "$1" && tar xf -) || return 1
  for f in "$1/skills/alter/SKILL.md" "$1"/skills/alter/references/learned/*.md; do
    [ -f "$f" ] || continue
    sed '/^<!-- learned-rules/q' "$f" > "$f.tmp" && mv "$f.tmp" "$f" || return 1
  done
  rm -f -- "$1"/evals/scenarios/L-[0-9][0-9][0-9].json &&
    git init -q -b main "$1" && git -C "$1" add -A && git -C "$1" commit -qm seed
}

# add_topic <repo> <name> <trigger>: a learned-rule topic file without rules,
# and its row in the core skill's trigger index, after the last existing row.
add_topic() {
  mkdir -p "$1/skills/alter/references/learned" &&
    printf '# Learned rules: %s\n\nFixture topic.\n\n<!-- learned-rules: appended by the learning loop, one rule per PR -->\n\n' \
      "$2" > "$1/skills/alter/references/learned/$2.md" &&
    python3 - "$1/skills/alter/SKILL.md" "$2" "$3" <<'PY'
import sys
path, name, trigger = sys.argv[1:]
lines = open(path, encoding="utf-8").read().split("\n")
rows = [i for i, line in enumerate(lines) if line.startswith("| `references/learned/")]
if not rows:
    sys.exit("add_topic: the core skill has no trigger index row to follow")
lines.insert(rows[-1] + 1, f"| `references/learned/{name}.md` | {trigger} |")
open(path, "w", encoding="utf-8").write("\n".join(lines))
PY
}

# A fake gh that keeps issues as JSON files under $GHS. It implements only the
# calls bin/alter makes, and fails loudly on anything else. GH_FAKE_FAIL=<issue
# subcommand> makes that subcommand fail, as an unavailable GitHub would.
# Comments and closings carry timestamps from a counter, so their order is
# exact even within one second; while $GHS/frozen-clock exists the counter
# stands still (events in the same second). $GHS/close-before-comment closes
# the issue just before the next comment lands (someone closing it while a
# note runs), once.
make_fake_gh() {
  export GHS="$T/ghs"
  mkdir -p "$GHS/issues"
  cat > "$T/stubs/gh" <<'SH'
#!/usr/bin/env bash
set -u
printf '%s\n' "$*" >> "$GHS/calls.log"
[ "${1:-}" != auth ] || { [ ! -e "$GHS/logged-out" ]; exit; }
[ "${1:-}" != label ] || exit 0
if [ "${1:-}" = api ]; then
  [ "${GH_FAKE_FAIL:-}" != api ] || { echo "fake gh: api unavailable" >&2; exit 1; }
  [ "${2:-}" = user ] || { echo "fake gh: unsupported: $*" >&2; exit 9; }
  printf '%s\n' "${GH_FAKE_USER:-o}"; exit 0
fi
[ "${1:-}" = issue ] || { echo "fake gh: unsupported: $*" >&2; exit 9; }
tick() {
  n=$(cat "$GHS/clock" 2>/dev/null || echo 0)
  [ -e "$GHS/frozen-clock" ] || n=$((n + 1))
  printf '%s\n' "$n" > "$GHS/clock"; printf '2026-01-01T00:%08dZ' "$n"
}
sub=$2; shift 2
[ "${GH_FAKE_FAIL:-}" != "$sub" ] || { echo "fake gh: $sub unavailable" >&2; exit 1; }
num='' json='' q='' title='' body='' label='' state=open add=''
while [ "$#" -gt 0 ]; do
  case $1 in
    -R|--limit|--color|--description) shift 2 ;;
    --label) label=$2; shift 2 ;;
    --state) state=$2; shift 2 ;;
    --json) json=$2; shift 2 ;;
    -q) q=$2; shift 2 ;;
    --title) title=$2; shift 2 ;;
    --body) body=$2; shift 2 ;;
    --add-label) add=$2; shift 2 ;;
    *) num=$1; shift ;;
  esac
done
f="$GHS/issues/$num.json"
case $sub in
  list)
    jq -s --arg l "$label" --arg s "$state" \
      'map(select((.labels | index($l)) and ($s == "all" or ($s == "open" and .state == "OPEN") or ($s == "closed" and .state == "CLOSED"))))
       | map({number, title, state, author})' "$GHS"/issues/*.json 2>/dev/null || echo '[]' ;;
  create)
    n=$(( $(ls "$GHS/issues" | wc -l) + 1 ))
    jq -n --argjson n "$n" --arg t "$title" --arg b "$body" --arg l "$label" --arg u "${GH_FAKE_USER:-o}" \
      '{number: $n, title: $t, body: $b, state: "OPEN", labels: [$l], comments: [], author: {login: $u}, url: "https://github.com/o/r/issues/\($n)"}' \
      > "$GHS/issues/$n.json"
    echo "https://github.com/o/r/issues/$n" ;;
  view)
    [ -f "$f" ] || exit 1
    if [ -n "$q" ]; then jq -r "$q" "$f"; else jq "{$(printf '%s' "$json" | sed 's/[A-Za-z]*/&: .&/g')}" "$f"; fi ;;
  comment)
    if [ -e "$GHS/close-before-comment" ]; then
      rm -f "$GHS/close-before-comment"
      jq --arg at "$(tick)" '.state = "CLOSED" | .closedAt = $at' "$f" > "$f.t" && mv "$f.t" "$f"
    fi
    jq --arg b "$body" --arg u "${GH_FAKE_USER:-o}" --arg at "$(tick)" '.comments += [{body: $b, author: {login: $u}, createdAt: $at}]' "$f" > "$f.t" && mv "$f.t" "$f" ;;
  reopen) jq '.state = "OPEN" | .closedAt = null' "$f" > "$f.t" && mv "$f.t" "$f" ;;
  close) jq --arg at "$(tick)" '.state = "CLOSED" | .closedAt = $at' "$f" > "$f.t" && mv "$f.t" "$f" ;;
  edit) jq --arg l "$add" '.labels += [$l]' "$f" > "$f.t" && mv "$f.t" "$f" ;;
  *) echo "fake gh: unsupported issue $sub" >&2; exit 9 ;;
esac
SH
  chmod +x "$T/stubs/gh"
}
