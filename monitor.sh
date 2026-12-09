#!/usr/bin/env bash
# monitor.sh <topic> [--once] [--no-color] | --self-test — the topic's live
# panel: planning's or delivery's, as PILOT.md's "Which you are" chooses,
# switched when the topic moves on and drawn from a newer version once it
# adopts one; the flags are the stage panel's. It ends once the topic's
# checkout of the workflow is removed; killed outright (SIGKILL), it leaves
# the stage's panel drawing.
set -uo pipefail
export LC_ALL=C
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
TICK=${MONITOR_TICK:-2}   # seconds between looks; the self-test moves it

# stage <topic> -> planning or delivery: the first row of PILOT.md's table that holds
stage() {
  if [ ! -f "$1/topic.kv" ] || [ -f "$1/plan.amend" ] || [ ! -f "$1/plan.converged" ]; then echo planning
  elif [ -f "$1/delivery/ledger.tsv" ] || bash "$HERE/contract/plan_check.sh" converged "$1" > /dev/null 2>&1; then echo delivery
  else echo planning; fi
}

# The stage's panel runs in a process group of its own, so that stopping it
# stops what it runs too: a reading of planning's gate can outlast its panel.
CHILD=""
begin() { set -m; bash "$HERE/$1-workflow/monitor.sh" "${ARGS[@]}" & CHILD=$!; set +m; }
end() { [ -z "$CHILD" ] || { kill -TERM -- "-$CHILD" 2>/dev/null; wait "$CHILD" 2>/dev/null; }; CHILD=""; }
follow() {
  local at s rc up h n
  trap 'end; exit 130' INT TERM HUP
  at=$(git -C "$HERE" rev-parse -q --verify HEAD 2>/dev/null)
  while :; do
    s=$(stage "$T"); begin "$s"
    [ -z "$ONCE" ] || { wait "$CHILD"; exit; }   # one frame: it ends with its panel, not a look later
    # each look reads first, then asks whether the checkout is still there: a reading of one that went means nothing
    while sleep "$TICK"; do
      kill -0 "$CHILD" 2>/dev/null; up=$?
      h=$(git -C "$HERE" rev-parse -q --verify HEAD 2>/dev/null); n=$(stage "$T")
      [ -f "$HERE/monitor.sh" ] || { end; echo "monitor: the topic's checkout of the workflow is gone; the panel ends"; exit 0; }
      [ "$up" -eq 0 ] || { wait "$CHILD"; rc=$?; end; exit "$rc"; }
      [ "$h" = "$at" ] || { end; exec bash "$HERE/monitor.sh" "${ARGS[@]}"; }
      [ "$n" = "$s" ] || { end; break; }
    done
  done
}

self_test() {
  local t c n=0 got="" old rc pass=0 fail=0
  R=""; W=$(mktemp -d "${TMPDIR:-/tmp}/monitor.XXXXXX") || return 2   # the exit trap reads both, after this returns
  trap '[ -z "$R" ] || kill "$R" 2>/dev/null; rm -rf "$W"' EXIT
  verdict() { if [ "$2" = "$3" ]; then pass=$((pass + 1)); echo "  ok   $1"; else fail=$((fail + 1)); printf '  FAIL %s\n         got: %s\n         wanted: %s\n' "$1" "$2" "$3"; fi; }
  sign() { printf 'hash: %s\ntime: 1\nsigned: d\n' "$(bash "$HERE/contract/plan_check.sh" hash "$1")" > "$1/plan.converged"; }
  mk() { # <name> [kv|ledger|amend|signed|changed]... -> a topic holding those
    local t=$W/$1 a; shift; mkdir -p "$t/plan" "$t/delivery"; echo s1 > "$t/plan/order"
    for a in "$@"; do case $a in
      kv) echo 'repo=/x' > "$t/topic.kv" ;; ledger) : > "$t/delivery/ledger.tsv" ;; amend) : > "$t/plan.amend" ;;
      signed) sign "$t" ;; changed) sign "$t"; echo s2 >> "$t/plan/order" ;;
    esac; done; echo "$t"
  }
  for c in "ledger signed" "kv ledger signed amend" "kv ledger" "kv changed" "kv changed ledger" "kv signed"; do
    n=$((n + 1)); got+="$(stage "$(mk "s$n" $c)") "
  done
  verdict "planning: no topic.kv, a hand-back, no signature, a plan changed before delivery ran; delivery: changed after it ran, signed" \
    "$got" "planning planning planning planning delivery delivery "

  # a checkout of the workflow whose stage panels each run a process of their own and say which
  mkdir -p "$W/wf"; cp "${BASH_SOURCE[0]}" "$W/wf/monitor.sh"; cp -R "$HERE/contract" "$W/wf/contract"
  for c in planning delivery; do mkdir -p "$W/wf/$c-workflow"
    printf 'case " $* " in *" --once "*) echo %s; exit 3 ;; esac; sleep 300 & echo "$$ $!" > %s/%s.pids; wait\n' "$c" "$W" "$c" > "$W/wf/$c-workflow/monitor.sh"; done
  git -C "$W/wf" init -q && git -C "$W/wf" add -A && git -C "$W/wf" -c user.name=t -c user.email=t@t commit -qm t || return 2
  live() { local p k=0; for p in $1; do ! kill -0 "$p" 2>/dev/null || k=$((k + 1)); done; echo "$k"; }   # <pids> -> how many run
  soon() { local i; for i in $(seq 50); do eval "$1" && return 0; sleep 0.1; done; return 1; }   # <condition>, within 5 s
  ends() { soon "! kill -0 $R 2>/dev/null" || kill -KILL "$R"; wait "$R"; }   # the root's status: 137 if it did not end within 5 s
  start() { # <stage it shows, or -> [<flag>]: the root under job control, its signals at their defaults whatever started this test ignores
    rm -f "$W"/*.pids; set -m; MONITOR_TICK=${LOOK:-0.1} perl -e '$SIG{$_} = "DEFAULT" for qw(INT TERM HUP); exec @ARGV' bash "$W/wf/monitor.sh" "$t" "${@:2}" > "$W/out" 2>&1 & R=$!; set +m
    [ "$1" = - ] || { soon "[ -s '$W/$1.pids' ]"; old=$(cat "$W/$1.pids"); }
  }
  t=$(mk p kv); start planning; sign "$t"; soon "[ -s '$W/delivery.pids' ]"; sleep 0.3
  verdict "signed, it turns to delivery's panel, and planning's is gone with what it ran" "$(live "$old") $(live "$(cat "$W/delivery.pids")")" "0 2"
  old=$(cat "$W/delivery.pids"); rm "$W/delivery.pids"   # a newer version whose root says it runs
  { sed 1q "$W/wf/monitor.sh"; printf ': > %q\n' "$W/new"; sed 1d "$W/wf/monitor.sh"; } > "$W/m"; mv "$W/m" "$W/wf/monitor.sh"
  git -C "$W/wf" -c user.name=t -c user.email=t@t commit -qam adopt; soon "[ -s '$W/delivery.pids' ]"; sleep 0.3
  verdict "a newer version adopted, its root draws from there, the old panel gone" \
    "$(live "$old") $(live "$(cat "$W/delivery.pids")") $(live "$R") $([ -e "$W/new" ] && echo new)" "0 2 1 new"
  got=""; for c in INT TERM HUP; do
    [ "$c" = INT ] || start delivery; old=$(cat "$W/delivery.pids"); kill -"$c" "$R"; ends; got+="$? $(live "$old") "
  done
  verdict "stopped by Ctrl-C, a kill or a closed terminal, it stops its stage's panel and what that runs" "$got" "130 0 130 0 130 0 "
  LOOK=60 start - --once; ends; rc=$?
  verdict "--once: one frame of the topic's stage, and it ends with that panel's status, a look not yet due" "$(cat "$W/out") $rc" "delivery 3"
  # a git that takes the checkout away as the root reads it: a look taken before the reading misses that
  mkdir "$W/bin"; printf '#!/usr/bin/env bash\n[ ! -e %q ] || mv %q %q 2>/dev/null\nexec %q "$@"\n' "$W/go" "$W/wf" "$W/gone" "$(command -v git)" > "$W/bin/git"
  chmod +x "$W/bin/git"; PATH="$W/bin:$PATH" start delivery; : > "$W/go"; ends; rc=$?; R=""
  verdict "its checkout removed while it reads it, it ends by itself, and its stage's panel with it" "$rc $(live "$old")" "0 0"
  echo "summary: $pass passed, $fail failed"
  [ "$fail" -eq 0 ]
}

usage="usage: monitor.sh <topic> [--once] [--no-color] | --self-test"
[ "${1:-}" != --self-test ] || { self_test; exit; }
ARGS=("$@"); T=""; ONCE=""; for a in "$@"; do case $a in --once) ONCE=1 ;; --no-color) ;; -*) echo "$usage" >&2; exit 2 ;; *) T=$a ;; esac; done
[ -n "$T" ] && [ -d "$T" ] || { echo "$usage" >&2; exit 2; }
follow
