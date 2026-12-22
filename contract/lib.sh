#!/usr/bin/env bash
# lib.sh — the readers plan_check.sh, anchor.sh, workflow.sh and both stages
# share. Sourced, never run. The file shapes are PLAN.md's.

die() { echo "$PROG: $*" >&2; exit 2; }

# an empty array expands cleanly under `set -u` only from bash 4.4 on
[ "${BASH_VERSINFO[0]}" -gt 4 ] || { [ "${BASH_VERSINFO[0]}" -eq 4 ] && [ "${BASH_VERSINFO[1]}" -ge 4 ]; } \
  || die "needs bash 4.4 or later; this is $BASH_VERSION"

# A topic argument is the topic directory; its plan is <topic>/plan.
# Callers run this in $( ), so they add `|| exit 2` themselves.
topic_dir() { # <arg> -> absolute path; refuses what is not a directory
  [ -d "$1" ] || die "no such topic directory: $1"
  (cd "$1" && pwd -P)
}
plan_of() { # <topic arg> -> sets TOPIC and PLAN
  TOPIC=$(topic_dir "$1") || exit 2; PLAN=$TOPIC/plan
  [ -d "$PLAN" ] || die "no plan directory: $PLAN"
}

# kv_load <file>: fills KV (key -> value) and KV_ORDER (keys in file order).
# A line that is not key=value and a repeated key go to KV_BAD, one per line.
declare -A KV=()
KV_ORDER=()
KV_BAD=""
kv_load() {
  local line key n=0
  KV=(); KV_ORDER=(); KV_BAD=""
  while IFS= read -r line || [ -n "$line" ]; do
    n=$((n + 1))
    case $line in ''|'#'*) continue ;; esac
    [[ $line =~ ^[[:space:]]*$ ]] && continue
    if [[ $line != *=* || $line == =* ]]; then
      KV_BAD+="line $n is not key=value"$'\n'; continue
    fi
    key=${line%%=*}
    if [ -n "${KV[$key]+x}" ]; then KV_BAD+="key $key appears twice (line $n)"$'\n'; continue; fi
    KV[$key]=${line#*=}; KV_ORDER+=("$key")
  done < "$1"
}

# kv_get <kv file> <key>: REPLY, the value, without trailing blanks or a
# carriage return; rc 1 and nothing in it when the file or the key is absent.
# It starts no process: $(kvf ...) starts one for each key read.
kv_get() {
  local l; REPLY=""; [ -f "$1" ] || return 1
  while IFS= read -r l || [ -n "$l" ]; do
    [[ $l == "$2="* ]] || continue
    l=${l:${#2}+1}; REPLY=${l%"${l##*[! $'\t\r']}"}; return 0
  done < "$1"
  return 1
}
# kvf <kv file> <key> -> that value on a line; nothing when the key is absent
kvf() { [ -f "$1" ] || return 1; ! kv_get "$1" "$2" || printf '%s\n' "$REPLY"; }

# hdr_vals <file> <key>: HDRS, every value of that key in the document's
# header, in order. The header ends at the first blank line. It starts no
# process; neither does hdr_get: REPLY, the first of them, nothing when the
# file or the key is absent. hdr prints them, one per line.
hdr_vals() {
  local l; HDRS=(); [ -f "$1" ] || return 0
  while IFS= read -r l || [ -n "$l" ]; do
    [ -n "${l//[ $'\t']/}" ] || break
    if [[ $l == "$2: "* ]]; then HDRS+=("${l:${#2}+2}"); elif [ "$l" = "$2:" ]; then HDRS+=(""); fi
  done < "$1"
}
hdr_get() { hdr_vals "$@"; REPLY=${HDRS[0]:-}; }
hdr() { hdr_vals "$@"; [ "${#HDRS[@]}" -eq 0 ] || printf '%s\n' "${HDRS[@]}"; }

# hdr_keys <file>: the header's keys, one per line, in order (repeats kept);
# a header line with no "key:" prefix prints as "?<the line>".
hdr_keys() {
  awk '
    /^[ \t]*$/ { exit }
    {
      i = index($0, ":"); k = substr($0, 1, i - 1)
      if (i < 2 || k !~ /^[A-Za-z_][A-Za-z0-9_.-]*$/ || (length($0) > i && substr($0, i + 1, 1) != " ")) print "?" $0
      else print k
    }' "$1"
}

is_id() { [[ $1 =~ ^[A-Za-z0-9_-]+$ ]]; }
is_pos_int() { [[ $1 =~ ^[1-9][0-9]*$ ]]; }

# A table file is TAB-separated with a fixed number of fields, none empty.
# rows_bad <file> <fields> -> the numbers of the lines that are not such rows
rows_bad() {
  awk -F'\t' -v n="$2" '{ ok = (NF == n); for (i = 1; ok && i <= NF; i++) if ($i == "") ok = 0; if (!ok) print NR }' "$1"
}
# rows_good <file> <fields> -> the rows that are, unchanged
rows_good() {
  awk -F'\t' -v n="$2" '{ ok = (NF == n); for (i = 1; ok && i <= NF; i++) if ($i == "") ok = 0; if (ok) print }' "$1"
}

# pin_get <plan dir> <name>: PIN_PATH and PIN_SHA, that pin's checkout and
# commit; rc 1 when no such pin. It starts no process.
pin_get() {
  local l; PIN_PATH=""; PIN_SHA=""; [ -f "$1/pins" ] || return 1
  while IFS= read -r l || [ -n "$l" ]; do
    [[ $l == "$2"$'\t'?*$'\t'?* ]] || continue
    l=${l#*$'\t'}; [[ ${l#*$'\t'} != *$'\t'* ]] || continue   # a row: three fields, none empty
    PIN_PATH=${l%%$'\t'*}; PIN_SHA=${l#*$'\t'}; return 0
  done < "$1/pins"
  return 1
}

# The directory that holds a checkout's shared git data: equal for every
# worktree of one repository, so it tells whether two paths are the same one.
common_dir() { # <checkout> -> absolute path; rc 1 when not a git checkout
  local d
  d=$(git -C "$1" rev-parse --git-common-dir 2>/dev/null) || return 1
  (cd "$1" && cd "$d" && pwd -P)
}

# git_clean <checkout> [--tracked]: rc 0 only when git succeeds and reports no
# changes (tracked files only with --tracked). A failed status is not clean.
git_clean() {
  local out
  out=$(git -C "$1" status --porcelain ${2:+--untracked-files=no} 2>/dev/null) && [ -z "$out" ]
}

# plan_hash <plan dir> [<exclude ERE on ./path>]: PLAN.md's "The plan hash"
# (every regular file, or those not matching the exclude regex). rc 1 on any
# read fault; what it printed then is not a hash.
plan_hash() {
  (
    cd "$1" || exit 1
    l=$(find . -type f | LC_ALL=C sort) || exit 1    # a directory it cannot list is a plan it cannot hash
    [ -n "$l" ] || { git hash-object --stdin < /dev/null; exit; }
    mapfile -t all <<< "$l"
    fs=()
    for f in "${all[@]}"; do
      if [ -n "${2:-}" ]; then [[ $f =~ $2 ]]; rc=$?; [ "$rc" -ne 2 ] || exit 1; [ "$rc" -eq 0 ] && continue; fi
      fs+=("$f")
    done
    [ "${#fs[@]}" -gt 0 ] || { git hash-object --stdin < /dev/null; exit; }
    # every file by one git, each named with its ./: a line that begins with a quote git would read as quoted
    mapfile -t os < <(printf '%s\n' "${fs[@]}" | git hash-object --no-filters --stdin-paths)
    [ "${#os[@]}" -eq "${#fs[@]}" ] || exit 1
    for i in "${!fs[@]}"; do printf '%s %s\n' "${os[i]}" "${fs[i]#./}"; done | git hash-object --stdin
  )
}
