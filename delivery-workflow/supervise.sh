#!/usr/bin/env bash
# supervise.sh — keeps a topic's conductor running and the owner told
# (protocol.md, "Supervision"). launch.sh starts it in the background.
#
#   supervise.sh <topic>
set -uo pipefail
export LC_ALL=C
PROG=supervise
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib.sh"
[ $# -eq 1 ] || die "usage: supervise.sh <topic>"
TOPIC=$(topic_dir "$1") || exit 2
D="$TOPIC/delivery"; S="$D/supervisor"
INTERVAL=2700; REPEATS=6; CRASHES=3
snapshot "$TOPIC"
START=$(plat_starttime $$) || exit 1
state() { # <repeats sent> [<why it stopped>]
  { printf 'pid=%s\nstart=%s\nt=%s\nrepeats=%s\ncrashes=%s\n' "$$" "$START" "$T0" "$1" "$crashes"
    [ -z "${WF_LAUNCH_ID:-}" ] || printf 'attempt=%s\n' "$WF_LAUNCH_ID"
    [ -z "${2:-}" ] || printf 'stopped=%s\n' "$2"; } > "$S.tmp.$$" && mv "$S.tmp.$$" "$S"
}
crashes=0; T0=$(date +%s); state 0 || exit 1
trap 'exit 0' TERM INT                          # launch.sh stop: the repeats end, the park stands

while :; do
  bash "$HERE/conductor.sh" "$TOPIC"; rc=$?
  case $rc in
    0) exit 0 ;;
    20) break ;;
  esac
  crashes=$((crashes + 1)); state 0
  if [ "$crashes" -ge "$CRASHES" ]; then
    state 0 crashes
    notice page crashed "$(basename "$TOPIC"): the conductor crashed $crashes times (last exit $rc); see $D/supervisor.log" || true
    exit 1
  fi
  sleep 5
done

# the park's own notice went out with it; repeat it while nobody answers. An
# ack since the last notice holds the next repeat, once. A plan handed back is
# planning's to answer: the supervisor's record is written at each look, and a
# change under plan/ since then shows planning at work on it.
id=$(kvf "$D/park" id); n=0; last=$(date +%s); state 0
while [ "$(kvf "$D/park" resolved)" = 0 ] && [ "$(kvf "$D/park" id)" = "$id" ]; do
  now=$(date +%s)
  if [ "$now" -ge $((last + INTERVAL)) ]; then
    if [ "$(kvf "$D/ack" park)" = "$id" ] && [ "$(kvf "$D/ack" t)" -ge "$last" ]; then :
    elif [ "$(kvf "$D/park" reason)" = plan_amend ] && [ -n "$(find "$TOPIC/plan" -newer "$S" 2> /dev/null | head -1)" ]; then state "$n"
    elif [ "$n" -lt "$REPEATS" ]; then
      n=$((n + 1)); state "$n"
      notice page "park.$(kvf "$D/park" reason)" "$(basename "$TOPIC") is still parked ($n/$REPEATS): $(kvf "$D/park" detail)" || true
    else
      notice page "park.$(kvf "$D/park" reason)" "$(basename "$TOPIC") is still parked; no more repeats until it is launched again" || true
      exit 0
    fi
    last=$now
  fi
  sleep 1 & wait $!
done
exit 0
