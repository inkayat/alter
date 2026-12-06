#!/usr/bin/env bash
# install.sh - link the alter worker agent into this machine. Rerunnable: every
# step states an end state and changes only what is needed to reach it.
#
#   1. links skills/alter and skills/qa-acceptance into ~/.agents/skills
#   2. clones each pinned external skill pack (skills/external.lock) into a
#      machine-local cache at its exact commit, and links the named skills
#   3. links bin/alter onto PATH (~/.local/bin)
#
# It never stores a credential, never touches a project, and never rewrites a
# link it cannot prove is its own.
#
# Usage:
#   ./install.sh            reconcile
#   ./install.sh --verify   report drift without changing anything; exits 1 on
#                           any drift or failure
set -u

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
SKILLS_ROOT="${ALTER_SKILLS_ROOT:-$HOME/.agents/skills}"
SKILL_CACHE="${ALTER_SKILL_CACHE:-$HOME/.local/share/alter/skills-src}"
BIN_DIR="${ALTER_BIN_DIR:-$HOME/.local/bin}"
export GIT_OPTIONAL_LOCKS=0

VERIFY=0
case ${1:-} in
  '') ;;
  --verify) VERIFY=1 ;;
  *) printf 'install: unknown argument %s (expected --verify)\n' "$1" >&2; exit 2 ;;
esac

changed=0
failed=0
ok()       { printf '  ok      %s\n' "$1"; }
changedf() { printf '  changed %s\n' "$1"; changed=$((changed + 1)); }
driftf()   { printf '  DRIFT   %s\n' "$1"; changed=$((changed + 1)); }
warn()     { printf '  warn    %s\n' "$1"; }
failf()    { printf '  FAIL    %s\n' "$1" >&2; failed=1; }
step()     { printf '\n%s\n' "$1"; }
would() { if [ "$VERIFY" -eq 1 ]; then driftf "$1"; return 1; fi; return 0; }

command -v git >/dev/null 2>&1 || { printf 'install: git is required\n' >&2; exit 1; }

# Link ownership: a source is linkable only when its physical path stays inside
# this checkout or the pack cache; an existing link is current only when its
# chain reaches that path without leaving the tree. Anything else is reported
# and left alone.
physical() { # <path> -> <path> with its parent directories resolved
  local dir
  case $(basename "$1") in
    # A terminal . or .. names a directory, not an entry: resolve it whole.
    .|..) (CDPATH='' cd -P "$1" 2>/dev/null && pwd -P); return ;;
  esac
  dir=$(CDPATH='' cd -P "$(dirname "$1")" 2>/dev/null && pwd -P) || return 1
  printf '%s/%s\n' "${dir%/}" "$(basename "$1")"
}
owned_source() { # <target> ; sets OWNED_ROOT and OWNED, fails when missing or outside its tree
  OWNED_ROOT='' OWNED=''
  case $1 in
    "$ROOT"/*) OWNED_ROOT=$ROOT ;;
    "$SKILL_CACHE"/*) OWNED_ROOT=$SKILL_CACHE ;;
    *) return 1 ;;
  esac
  [ -e "$1" ] || return 1
  OWNED_ROOT=$(CDPATH='' cd -P "$OWNED_ROOT" 2>/dev/null && pwd -P) || return 1
  OWNED=$(physical "$1") || return 1
  case $OWNED in "$OWNED_ROOT"/*) return 0 ;; esac
  return 1
}
reaches_owned() { # <link> ; its chain reaches $OWNED and never leaves $OWNED_ROOT
  local p=$1 text hop n=0
  while [ "$n" -lt 40 ]; do
    text=$(readlink "$p") || return 1
    case $text in /*) hop=$text ;; *) hop="$(dirname "$p")/$text" ;; esac
    hop=$(physical "$hop") || return 1
    [ "$hop" != "$OWNED" ] || return 0
    case $hop in "$OWNED_ROOT"/*) ;; *) return 1 ;; esac
    [ -L "$hop" ] || return 1
    p=$hop
    n=$((n + 1))
  done
  return 1
}
relative_to() { # <physical dir> <physical path> -> <path> spelled from <dir>
  local from=${1%/}/ up=''
  while [ "${2#"$from"}" = "$2" ]; do
    from=${from%/*/}/
    up="../$up"
  done
  printf '%s%s\n' "$up" "${2#"$from"}"
}
link_to() { # <target> <link> ; creates a missing link, never rewrites an existing one
  local target=$1 link=$2 dir
  if ! owned_source "$target"; then
    failf "$target is missing or outside its own tree; not linking $link"
    return 0
  fi
  if [ -L "$link" ]; then
    if reaches_owned "$link"; then
      ok "$link"
    else
      failf "$link points at $(readlink "$link"), not $target; leaving it alone (remove it to relink)"
    fi
    return 0
  fi
  if [ -e "$link" ]; then
    warn "$link exists and is not one of ours; leaving it alone"
    return 0
  fi
  would "link $link -> $target" || return 0
  mkdir -p "$(dirname "$link")"
  if dir=$(CDPATH='' cd -P "$(dirname "$link")" 2>/dev/null && pwd -P) \
     && ln -s "$(relative_to "$dir" "$OWNED")" "$link"; then
    changedf "linked $link"
  else
    failf "cannot link $link"
  fi
}

step '1. alter skills'
for skill_dir in "$ROOT"/skills/*/; do
  [ -f "$skill_dir/SKILL.md" ] || continue
  link_to "${skill_dir%/}" "$SKILLS_ROOT/$(basename "$skill_dir")"
done

step '2. pinned external skill packs'
PACK_DRIFT=$(mktemp "${TMPDIR:-/tmp}/alter-drift.XXXXXX") && PACK_FAIL=$(mktemp "${TMPDIR:-/tmp}/alter-fail.XXXXXX") || exit 1
lock="$ROOT/skills/external.lock"
if [ ! -f "$lock" ]; then
  warn 'no skills/external.lock; skipping external packs'
else
  # One checkout per repository, at the pinned commit.
  repos=$(awk -F'\t' '/^[^#]/ && NF >= 5 {print $2 "\t" $3}' "$lock" | sort -u)
  printf '%s\n' "$repos" | while IFS="$(printf '\t')" read -r repo sha; do
    [ -n "${repo:-}" ] || continue
    dest="$SKILL_CACHE/$(printf '%s' "$repo" | tr '/' '-')"
    if [ -d "$dest/.git" ] && [ "$(git -C "$dest" rev-parse HEAD 2>/dev/null)" = "$sha" ]; then
      printf '  ok      %s at %s\n' "$repo" "${sha%"${sha#???????}"}"
      continue
    fi
    if [ "$VERIFY" -eq 1 ]; then printf '  DRIFT   %s is not at %s\n' "$repo" "$sha"; printf 'x\n' >> "$PACK_DRIFT"; continue; fi
    mkdir -p "$SKILL_CACHE"
    if [ ! -d "$dest/.git" ]; then
      git clone -q "https://github.com/$repo.git" "$dest" || { printf '  FAIL    cannot clone %s\n' "$repo" >&2; printf 'x\n' >> "$PACK_FAIL"; continue; }
    fi
    git -C "$dest" fetch -q --all 2>/dev/null
    if git -C "$dest" checkout -q "$sha" 2>/dev/null; then
      printf '  changed %s pinned to %s\n' "$repo" "${sha%"${sha#???????}"}"; printf 'x\n' >> "$PACK_DRIFT"
    else
      printf '  FAIL    %s has no commit %s\n' "$repo" "$sha" >&2; printf 'x\n' >> "$PACK_FAIL"
    fi
  done

  while IFS="$(printf '\t')" read -r id repo sha path name; do
    case ${id:-} in ''|\#*) continue ;; esac
    [ -n "${name:-}" ] || continue
    src="$SKILL_CACHE/$(printf '%s' "$repo" | tr '/' '-')/$path"
    if [ ! -f "$src/SKILL.md" ]; then
      if [ "$VERIFY" -eq 1 ]; then driftf "$id: pack not installed at $src"; else failf "$id: no SKILL.md at $src"; fi
      continue
    fi
    link_to "$src" "$SKILLS_ROOT/$name"
  done < "$lock"

  # addyosmani skills link to ../../references/*.md at their repository root.
  # From ~/.agents/skills/<name>/SKILL.md that path resolves to
  # ~/.agents/references, so that is where the repository's references belong.
  addy_refs="$SKILL_CACHE/addyosmani-agent-skills/references"
  [ ! -d "$addy_refs" ] || link_to "$addy_refs" "$(dirname "$SKILLS_ROOT")/references"
fi


step '3. command launcher'
link_to "$ROOT/bin/alter" "$BIN_DIR/alter"
case ":$PATH:" in
  *":$BIN_DIR:"*) ok "$BIN_DIR is on PATH" ;;
  *) warn "$BIN_DIR is not on PATH; add it to your shell profile" ;;
esac

# The pack loop runs in a pipeline subshell; its changes, drift and failures
# come back through files.
[ ! -s "$PACK_DRIFT" ] || changed=$((changed + $(wc -l < "$PACK_DRIFT")))
[ ! -s "$PACK_FAIL" ] || failed=1
rm -f "$PACK_DRIFT" "$PACK_FAIL"

if [ "$VERIFY" -eq 1 ]; then
  printf '\nverify: %s drift item(s), %s failure(s)\n' "$changed" "$failed"
  [ "$changed" -eq 0 ] && [ "$failed" -eq 0 ]
else
  printf '\ninstall: %s change(s), %s failure(s)\n' "$changed" "$failed"
  [ "$failed" -eq 0 ]
fi
