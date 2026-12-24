#!/usr/bin/env bash
# check_caps.sh — the repository's sizes against the caps in tools/caps.kv.
# Every top-level directory has a cap, and so do the root's own files, as `.`;
# a subdirectory or file named in caps.kv has one of its own besides. A cap is
# lines by default, or words with a trailing `w` (for example `3200w`).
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

count() { # <l|w> <repository> <file>... -> their lines or words together
  local mode=$1 repo=$2; shift 2
  ( cd "$repo" && wc "-$mode" -- "$@" ) | awk 'END { print $1 + 0 }'
}

check() { # <repository>
  local repo=$1 key cap mode limit unit n bad=0
  local -a all here
  local -A caps=() modes=() dirs=()
  while IFS='=' read -r key cap; do
    case $key in ''|'#'*) continue ;; esac
    case $cap in
      *[!0-9w]*|''|w|*w?*) echo "check_caps: $key has no number for its cap"; bad=1; continue ;;
      *w) modes[$key]=w; caps[$key]=${cap%w} ;;
      *)  modes[$key]=l; caps[$key]=$cap ;;
    esac
  done < "$repo/tools/caps.kv"
  mapfile -t all < <(git -C "$repo" ls-files --cached --others --exclude-standard)
  for f in "${all[@]}"; do
    case $f in */*) dirs[${f%%/*}]=1 ;; *) dirs[.]=1 ;; esac
  done
  while IFS= read -r key; do
    [ -n "$key" ] || continue
    [ -n "${caps[$key]:-}" ] || { echo "check_caps: $key has no cap in tools/caps.kv"; bad=1; }
  done < <(printf '%s\n' "${!dirs[@]}" | sort)
  while IFS= read -r key; do
    [ -n "$key" ] || continue
    here=()
    for f in "${all[@]}"; do
      case $key:$f in
        .:*/*) ;;
        .:*) here+=("$f") ;;
        *:"$key"|*:"$key"/*) here+=("$f") ;;
      esac
    done
    if [ "${#here[@]}" -eq 0 ]; then
      echo "check_caps: $key has a cap and names nothing"; bad=1; continue
    fi
    mode=${modes[$key]}; limit=${caps[$key]}; unit=lines; [ "$mode" != w ] || unit=words
    if ! n=$(count "$mode" "$repo" "${here[@]}"); then
      echo "check_caps: cannot count $key"; bad=1; continue
    fi
    if [ "$n" -gt "$limit" ]; then
      echo "check_caps: $key holds $n $unit, over its cap of ${limit}${mode/#l/}"; bad=1
    else
      echo "check_caps: $key $n of ${limit}${mode/#l/}"
    fi
  done < <(printf '%s\n' "${!caps[@]}" | sort)
  return "$bad"
}

self_test() {
  local rc fails=0 cases=0
  T=$(mktemp -d "${TMPDIR:-/tmp}/check-caps.XXXXXX") || return 2
  trap 'rm -rf "$T"' EXIT
  git init -q "$T/r" && mkdir -p "$T/r/x/sub" "$T/r/tools"
  printf 'one two\nthree\nfour\n' > "$T/r/x/f"
  printf 'alpha beta' > "$T/r/x/sub/a"
  printf 'gamma delta\n' > "$T/r/x/sub/b"
  printf 'one\n' > "$T/r/README"; printf 'big\n' > "$T/r/.gitignore"
  seq 50 > "$T/r/big"
  try() { # <label> <expected rc> <caps.kv lines>...
    local label=$1 want=$2; shift 2
    printf '%s\n' "$@" > "$T/r/tools/caps.kv"; check "$T/r" > /dev/null 2>&1; rc=$?
    cases=$((cases + 1))
    if [ "$rc" -eq "$want" ]; then echo "  ok   $label"; else echo "  FAIL $label (rc $rc, expected $want)"; fails=$((fails + 1)); fi
  }
  # the root's own files: README 1, .gitignore 1; x holds 4 lines (f 3, sub/a 0, sub/b 1)
  try "a directory exactly at its cap passes, and what is ignored is not counted" 0 .=2 x=4 tools=10
  try "one line over its cap fails" 1 .=2 x=3 tools=10
  try "a directory with no cap fails" 1 .=2 tools=10
  try "the root's own files count" 1 .=1 x=4 tools=10
  try "a file over its own cap fails though its directory is within" 1 .=2 x=4 tools=10 x/f=2
  try "a subdirectory word cap passes at its exact count without gluing files lacking a newline" 0 .=2 x=4 tools=10 x/sub=4w
  try "a subdirectory one word over its word cap fails" 1 .=2 x=4 tools=10 x/sub=3w
  try "a file word cap passes at its exact count and fails one word over" 0 .=2 x=4 tools=10 x/f=4w
  try "a file one word over its word cap fails" 1 .=2 x=4 tools=10 x/f=3w
  try "a cap that names nothing fails" 1 .=2 x=4 tools=10 gone=5
  try "a cap that is not a number fails" 1 .=2 x=1,200 tools=10
  try "a malformed word cap fails" 1 .=2 x=4w2 tools=10
  git -C "$T/r" add x/f && rm "$T/r/x/f"
  try "a missing tracked file fails closed" 1 .=2 x=4 tools=10 x/f=4w
  echo "summary: $((cases - fails)) passed, $fails failed"
  [ "$fails" -eq 0 ]
}

case ${1:-} in
  --self-test) self_test ;;
  '') check "$(cd "$HERE/.." && pwd)" ;;
  *) check "$1" ;;
esac
