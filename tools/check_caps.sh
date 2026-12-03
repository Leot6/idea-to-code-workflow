#!/usr/bin/env bash
# check_caps.sh — the repository's lines against the caps in tools/caps.kv.
# Every top-level directory has a cap, and so do the root's own files, as `.`;
# a file named in caps.kv has one of its own besides.
# Counted are the files git tracks or would track, so what is ignored is not.
#
#   check_caps.sh                 this repository
#   check_caps.sh <repository>    another one
#   check_caps.sh --self-test     the checker against small repositories of its own
# Exit: 0 everything within its cap · 1 something over its cap or without
# one, or a cap that names nothing or is not a number.
set -uo pipefail
export LC_ALL=C
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

lines() { # <repository> <file>... -> their lines together
  local n
  n=$(cd "$1" && shift && cat -- "$@" < /dev/null | wc -l)
  echo $((n))
}

check() { # <repository>
  local repo=$1 key cap n bad=0
  local -a all here
  local -A caps=() dirs=()
  while IFS='=' read -r key cap; do
    case $key in ''|'#'*) continue ;; esac
    case $cap in ''|*[!0-9]*) echo "check_caps: $key has no number for its cap"; bad=1; continue ;; esac
    caps[$key]=$cap
  done < "$repo/tools/caps.kv"
  mapfile -t all < <(git -C "$repo" ls-files --cached --others --exclude-standard)
  for f in "${all[@]}"; do
    case $f in */*) dirs[${f%%/*}]=1 ;; *) dirs[.]=1 ;; esac
  done
  for key in "${!caps[@]}"; do
    [ -n "${dirs[$key]:-}" ] || [ -f "$repo/$key" ] || { echo "check_caps: $key has a cap and names nothing"; bad=1; }
  done
  while IFS= read -r key; do
    if [ -z "${caps[$key]:-}" ]; then echo "check_caps: $key has no cap in tools/caps.kv"; bad=1; continue; fi
    here=()
    for f in "${all[@]}"; do
      case $key:$f in .:*/*) ;; .:*) here+=("$f") ;; *:"$key"/*) here+=("$f") ;; esac
    done
    n=$(lines "$repo" "${here[@]}")
    if [ "$n" -gt "${caps[$key]}" ]; then echo "check_caps: $key holds $n lines, over its cap of ${caps[$key]}"; bad=1
    else echo "check_caps: $key $n of ${caps[$key]}"; fi
  done < <(printf '%s\n' "${!dirs[@]}" | sort)
  while IFS= read -r key; do
    [ -n "$key" ] && [ -z "${dirs[$key]:-}" ] && [ -f "$repo/$key" ] || continue
    n=$(lines "$repo" "$key")
    if [ "$n" -gt "${caps[$key]}" ]; then echo "check_caps: $key holds $n lines, over its cap of ${caps[$key]}"; bad=1
    else echo "check_caps: $key $n of ${caps[$key]}"; fi
  done < <(printf '%s\n' "${!caps[@]}" | sort)
  return "$bad"
}

self_test() {
  local rc fails=0 cases=0
  T=$(mktemp -d "${TMPDIR:-/tmp}/check-caps.XXXXXX") || return 2
  trap 'rm -rf "$T"' EXIT
  git init -q "$T/r" && mkdir -p "$T/r/x" "$T/r/tools"
  printf 'a\nb\nc\n' > "$T/r/x/f"; printf 'one\n' > "$T/r/README"; printf 'big\n' > "$T/r/.gitignore"
  seq 50 > "$T/r/big"
  try() { # <label> <expected rc> <caps.kv lines>...
    local label=$1 want=$2; shift 2
    printf '%s\n' "$@" > "$T/r/tools/caps.kv"; check "$T/r" > /dev/null; rc=$?
    cases=$((cases + 1))
    if [ "$rc" -eq "$want" ]; then echo "  ok   $label"; else echo "  FAIL $label (rc $rc, expected $want)"; fails=$((fails + 1)); fi
  }
  # the root's own files: README 1, .gitignore 1; tools/caps.kv is the case's own lines
  try "a directory exactly at its cap passes, and what is ignored is not counted" 0 .=2 x=3 tools=10
  try "one line over its cap fails" 1 .=2 x=2 tools=10
  try "a directory with no cap fails" 1 .=2 tools=10
  try "the root's own files count" 1 .=1 x=3 tools=10
  try "a file over its own cap fails though its directory is within" 1 .=2 x=3 tools=10 x/f=2
  try "a cap that names nothing fails" 1 .=2 x=3 tools=10 gone=5
  try "a cap that is not a number fails" 1 .=2 x=1,200 tools=10
  echo "summary: $((cases - fails)) passed, $fails failed"
  [ "$fails" -eq 0 ]
}

case ${1:-} in
  --self-test) self_test ;;
  '') check "$(cd "$HERE/.." && pwd)" ;;
  *) check "$1" ;;
esac
