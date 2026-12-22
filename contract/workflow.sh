#!/usr/bin/env bash
# workflow.sh — the topic's own checkout of the workflow (PLAN.md), detached at
# the commit of the checkout that made or last moved it; nobody commits on it.
#
#   workflow.sh <topic> [--adopt] [--check]
#       --check refuses what the same request would refuse, and changes nothing
#
# Exit: 0 done · 2 a refused request or a usage error.
set -uo pipefail
export LC_ALL=C
PROG=workflow
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib.sh"

usage="usage: workflow.sh <topic> [--adopt] [--check]"
[ $# -ge 1 ] || die "$usage"
T=$1; shift; ADOPT=""; CHECK=""
for a in "$@"; do case $a in --adopt) ADOPT=1 ;; --check) CHECK=1 ;; *) die "$usage" ;; esac; done
TOPIC=$(topic_dir "$T") || exit 2
NAME=$(basename "$TOPIC"); is_id "$NAME" || die "the topic's name $NAME is not [A-Za-z0-9_-]+"
ROOT=$(cd "$HERE/.." && pwd -P)
NOW=$(git -C "$ROOT" rev-parse -q --verify HEAD) || die "$ROOT is not a git checkout of the workflow"
MAIN=$(git -C "$ROOT" worktree list --porcelain | sed -n '1s/^worktree //p')
WT="$(cd "$(dirname "$MAIN")" && pwd -P)/$(basename "$MAIN")-$NAME"
dirty() { ! git_clean "$1"; }
release_tags() { # <repo> <commit> -> annotated v<n>[.<m>[.<p>]] tags peeling to <commit>, one per line
  local out typ ref re='^v[1-9][0-9]*(\.(0|[1-9][0-9]*)){0,2}$'
  out=$(git -C "$1" for-each-ref --points-at "$2" --format='%(objecttype)%09%(refname:short)' 'refs/tags/v*') || return 1
  while IFS=$'\t' read -r typ ref; do
    if [ "$typ" = tag ] && [[ $ref =~ $re ]]; then printf '%s\n' "$ref"; fi
  done <<< "$out"
}

if [ -e "$WT" ]; then
  [ "$(common_dir "$WT")" = "$(common_dir "$ROOT")" ] || die "$WT exists and is not a checkout of this workflow"
  if [ -n "$ADOPT" ]; then
    [ "$WT" != "$ROOT" ] || die "the topic's own checkout has no other version to adopt: run this from the checkout whose version the topic is to take"
    ! dirty "$WT" || die "$WT holds changes nobody committed; put it back first"
  fi
fi
TAG=""; MSG=""
if [ -n "$ADOPT" ]; then
  tags=$(release_tags "$ROOT" "$NOW") || die "cannot read release tags in $ROOT"
  mapfile -t _t <<< "$tags"
  [ -n "${_t[0]:-}" ] || die "cannot adopt ${NOW:0:12}: no annotated release tag v<n>[.<m>[.<p>]] points to it"
  [ "${#_t[@]}" -eq 1 ] || die "cannot adopt ${NOW:0:12}: more than one release tag points to it (${_t[*]})"
  TAG=${_t[0]}
  MSG=$(git -C "$ROOT" for-each-ref --format='%(contents)' "refs/tags/$TAG") || die "cannot read tag message for $TAG"
  printf '%s' "$MSG" | grep -q '[^[:space:]]' || die "cannot adopt $TAG (${NOW:0:12}): tag message is empty"
fi
[ -z "$CHECK" ] || { echo "$WT"; exit 0; }
if [ ! -e "$WT" ] || [ -n "$ADOPT" ]; then
  FROM="new"
  if [ -n "$ADOPT" ] && [ -e "$WT" ] && OLD=$(git -C "$WT" rev-parse -q --verify HEAD 2>/dev/null); then
    old_tags=$(release_tags "$WT" "$OLD" 2>/dev/null || true)
    mapfile -t _ot <<< "$old_tags"
    if [ -n "${_ot[0]:-}" ] && [ "${#_ot[@]}" -eq 1 ]; then FROM=${_ot[0]}; else FROM="untagged ${OLD:0:12}"; fi
  fi
  ! dirty "$ROOT" || echo "$PROG: $ROOT holds changes nobody committed; the topic runs commit ${NOW:0:12} without them" >&2
  if [ -e "$WT" ]; then git -C "$WT" checkout -q --detach "$NOW" || die "cannot move $WT to ${NOW:0:12}"
  else git -C "$ROOT" worktree add -q --detach "$WT" "$NOW" || die "cannot make $WT"; fi
  [ -z "$ADOPT" ] || printf '%s: adopted %s (%s) from %s\n%s\n' "$PROG" "$TAG" "${NOW:0:12}" "$FROM" "$MSG" >&2
fi
echo "$WT"
