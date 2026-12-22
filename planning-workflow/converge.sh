#!/usr/bin/env bash
# converge.sh <topic> <decision id> — the plan converges (protocol.md,
# "Converge"); the gate is run once more, since a signature is itself a write.
# Exit: 0 written · 1 the gate is not at 0 · 2 refused.
set -uo pipefail
export LC_ALL=C
PROG=converge
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib.sh"

[ $# -eq 2 ] || die "usage: converge.sh <topic> <decision id>"
plan_of "$1"
HASH=$(plan_hash "$TOPIC/plan") || die "cannot hash $TOPIC/plan"
row=$(row_of "$TOPIC/planning/decisions.md" D "$2") || die "planning/decisions.md has no row $2"
decisions_init; decision_signed "$2" || die "decision $2 is not signed"
case $row in *"$HASH"*) ;; *) die "decision $2 does not carry the hash of the plan as it is now ($HASH): the owner signed another plan, or none" ;; esac

out=$(bash "$HERE/converge_check.sh" "$TOPIC" 2>&1); rc=$?
if [ "$rc" -ne 0 ]; then printf '%s\n' "$out"; [ "$rc" -eq 1 ] && exit 1; exit 2; fi

amendment
printf 'hash=%s\nlenses=%s\nsince=%s\ndone=%s\n' "$HASH" "$([ -n "$AMEND" ] && echo diff || echo 'meta red arch')" "${SINCE:-0}" "$DONE" \
  > "$TOPIC/planning/converged.kv.tmp.$$" && mv "$TOPIC/planning/converged.kv.tmp.$$" "$TOPIC/planning/converged.kv" \
  || die "cannot write $TOPIC/planning/converged.kv"
C="$TOPIC/planning/converged"; rm -rf "$C.tmp" && cp -R "$TOPIC/plan" "$C.tmp" && rm -rf "$C" && mv "$C.tmp" "$C" || die "cannot keep a copy of the plan that converged in $C"
{
  echo "hash: $HASH"
  echo "time: $(date +%s)"
  echo "signed: planning/decisions.md $2"
} > "$TOPIC/plan.converged.tmp.$$" && mv "$TOPIC/plan.converged.tmp.$$" "$TOPIC/plan.converged" || die "cannot write $TOPIC/plan.converged"
rm -f "$TOPIC/plan.amend"
echo "$PROG: plan $HASH converged; signed in decision $2"
