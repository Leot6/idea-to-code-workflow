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
dirty() { [ -n "$(git -C "$1" status --porcelain)" ]; }

if [ -e "$WT" ]; then
  [ "$(common_dir "$WT")" = "$(common_dir "$ROOT")" ] || die "$WT exists and is not a checkout of this workflow"
  if [ -n "$ADOPT" ]; then
    [ "$WT" != "$ROOT" ] || die "the topic's own checkout has no other version to adopt: run this from the checkout whose version the topic is to take"
    ! dirty "$WT" || die "$WT holds changes nobody committed; put it back first"
  fi
fi
[ -z "$CHECK" ] || { echo "$WT"; exit 0; }
if [ ! -e "$WT" ] || [ -n "$ADOPT" ]; then
  ! dirty "$ROOT" || echo "$PROG: $ROOT holds changes nobody committed; the topic runs commit ${NOW:0:12} without them" >&2
  if [ -e "$WT" ]; then git -C "$WT" checkout -q --detach "$NOW" || die "cannot move $WT to ${NOW:0:12}"
  else git -C "$ROOT" worktree add -q --detach "$WT" "$NOW" || die "cannot make $WT"; fi
fi
echo "$WT"
