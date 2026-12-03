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

# kvf <kv file> <key> -> the value, without trailing blanks or a carriage
# return; nothing when the file or the key is absent
kvf() { [ -f "$1" ] && awk -v k="$2" 'index($0, k "=") == 1 { v = substr($0, length(k) + 2); sub(/[ \t\r]+$/, "", v); print v; exit }' "$1"; }

# hdr <file> <key>: every value of that key in the document's header, one per
# line, in order. The header ends at the first blank line.
hdr() {
  awk -v k="$2" '
    /^[ \t]*$/ { exit }
    index($0, k ": ") == 1 { print substr($0, length(k) + 3) }
    $0 == (k ":") { print "" }' "$1"
}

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

# Ids are compared as text: awk would otherwise call 01 and 1 the same number.
# line_of <file> <text> -> the number of the first line that is exactly <text>
line_of() { awk -v x="$2" '$0 == (x "") { print NR; exit }' "$1"; }
# times_in <file> <text> -> how many lines are exactly <text>
times_in() { awk -v x="$2" '$0 == (x "") { n++ } END { print n + 0 }' "$1"; }

# A table file is TAB-separated with a fixed number of fields, none empty.
# rows_bad <file> <fields> -> the numbers of the lines that are not such rows
rows_bad() {
  awk -F'\t' -v n="$2" '{ ok = (NF == n); for (i = 1; ok && i <= NF; i++) if ($i == "") ok = 0; if (!ok) print NR }' "$1"
}
# rows_good <file> <fields> -> the rows that are, unchanged
rows_good() {
  awk -F'\t' -v n="$2" '{ ok = (NF == n); for (i = 1; ok && i <= NF; i++) if ($i == "") ok = 0; if (ok) print }' "$1"
}

# pin_row <plan dir> <name> -> "path<TAB>sha"; rc 1 when no such pin
pin_row() {
  [ -f "$1/pins" ] || return 1
  rows_good "$1/pins" 3 | awk -F'\t' -v n="$2" '$1 == (n "") { print $2 "\t" $3; found = 1; exit } END { exit !found }'
}

# The directory that holds a checkout's shared git data: equal for every
# worktree of one repository, so it tells whether two paths are the same one.
common_dir() { # <checkout> -> absolute path; rc 1 when not a git checkout
  local d
  d=$(git -C "$1" rev-parse --git-common-dir 2>/dev/null) || return 1
  (cd "$1" && cd "$d" && pwd -P)
}

# plan_hash <plan dir>: PLAN.md's "The plan hash". rc 1 when a file cannot be
# read; what it printed then is not a hash.
plan_hash() {
  (
    cd "$1" || exit 1
    find . -type f | sed 's|^\./||' | LC_ALL=C sort | while IFS= read -r f; do
      oid=$(git hash-object --no-filters -- "$f") || exit 1
      printf '%s %s\n' "$oid" "$f"
    done | git hash-object --stdin
  )
}
