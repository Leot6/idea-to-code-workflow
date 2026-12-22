#!/usr/bin/env bash
# gate.sh — runs a group of the gates topic.kv declares on a checkout's HEAD
# and records every run in delivery/gates.tsv (protocol.md, "Gates").
#
#   gate.sh <topic> slice <checkout> [<base>] [--pristine] the slice gates, on HEAD alone or <base>..HEAD
#   gate.sh <topic> final <checkout> <base> [--pristine]   the final gates, on <base>..HEAD
#
# Exit: 0 every gate passed · 1 a gate red, or passed on a checkout that was
# not clean or whose HEAD it moved, which proves nothing · 2 refused.
set -uo pipefail
export LC_ALL=C
PROG=gate
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib.sh"

usage="usage: gate.sh <topic> slice <checkout> [<base>] [--pristine] | gate.sh <topic> final <checkout> <base> [--pristine]"
PRISTINE=""; [ "${!#}" != --pristine ] || { PRISTINE=1; set -- "${@:1:$(($# - 1))}"; }
case ${2:-}:$# in slice:3|slice:4|final:4) ;; *) die "$usage" ;; esac
TOPIC=$(topic_dir "$1") || exit 2
GROUP=$2
CO=$(cd "$3" 2>/dev/null && pwd -P) || die "no such checkout: $3"
HEAD=$(git -C "$CO" rev-parse -q --verify HEAD^{commit}) || die "$CO is not a git checkout with a commit"
if [ "$GROUP" = slice ] && [ $# -eq 3 ]; then
  BASE=$(git -C "$CO" rev-parse -q --verify HEAD^^{commit}) || die "HEAD in $CO has no parent: a slice gate checks one commit against the one before it"
else
  BASE=$(git -C "$CO" rev-parse -q --verify "$4^{commit}") || die "no such commit: $4"
fi
snapshot "$TOPIC"
mkdir -p "$TOPIC/delivery/gates" || die "cannot create $TOPIC/delivery/gates"

for key in "${KV_ORDER[@]}"; do
  case $key in "gate.$GROUP".*) ;; *) continue ;; esac
  name=${key#gate.}; cmd=${KV[$key]}; fp=$(cmd_fp "$cmd")
  if green "$TOPIC" "$name" "$HEAD" "$fp" "$BASE"; then echo "$PROG: $name already green on ${HEAD:0:12}"; continue; fi
  t=$(date +%s); log="$TOPIC/delivery/gates/$t.$$.$name.log"
  cb=0; clean "$TOPIC" "$CO" && cb=1
  printf '%s\n' "$cmd" > "$log"
  ( cd "$CO" && env -i HOME="$HOME" PATH="$PATH" GATE_BASE="$BASE" GATE_HEAD="$HEAD" bash -c "$cmd" ) >> "$log" 2>&1 < /dev/null; rc=$?
  ha=$(git -C "$CO" rev-parse -q --verify HEAD) || ha=none
  [ -z "$PRISTINE" ] || leave "$TOPIC" "$CO"
  ca=0; clean "$TOPIC" "$CO" && ca=1
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
    "$t" "$name" "$rc" "$(( $(date +%s) - t ))" "$BASE" "$HEAD" "$ha" "$cb" "$ca" "$CO" "$log" "$fp" >> "$TOPIC/delivery/gates.tsv" \
    || die "cannot write $TOPIC/delivery/gates.tsv"
  if [ "$rc" -ne 0 ]; then echo "$PROG: $name RED (exit $rc) on ${HEAD:0:12}; its log: $log"; exit 1; fi
  if [ "$ha" != "$HEAD" ] || [ "$cb$ca" != 11 ]; then
    echo "$PROG: $name passed on ${HEAD:0:12}, but the checkout was not clean or HEAD moved, so the run proves nothing: commit or remove what is left, then run it again"; exit 1
  fi
  if [ "$GROUP" = final ] && [ "${CO##*/}" != "$(check_name "$TOPIC")" ]; then echo "$PROG: $name passed on ${HEAD:0:12} in this checkout, a trial: the conductor runs it again in a checkout of the commit alone"
  else echo "$PROG: $name green on ${HEAD:0:12}"; fi
done
exit 0
