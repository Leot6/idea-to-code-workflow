#!/usr/bin/env bash
# fake-run.sh — stands in for run.sh in a stage's self-check, which copies the
# workflow and puts this file in run.sh's place, the real one beside it as
# run.real.sh. A session is its scenario (the model names it, as for
# fake-cli.sh), played at once in the session's working directory, without
# tmux. start, continue, wait and stop keep the records run.sh keeps
# (session.kv, input.<n>.md, outcome.kv), in its order, print the outcome as
# it does and refuse what it refuses; every other command is the real one's. A scenario uses fake-cli.sh's words:
# saying the backend's overloaded text hands the step back, and quit ends the
# session.
set -uo pipefail
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
case ${1:-} in start|continue|wait|stop) ;; *) exec bash "$HERE/run.real.sh" "$@" ;; esac
CMD=$1; dir=$2; shift 2
declare -A A=(); while [ $# -gt 1 ]; do A[${1#--}]=$2; shift 2; done
kv() { local l; while IFS= read -r l || [ -n "$l" ]; do [ "${l%%=*}" != "$2" ] || { printf '%s\n' "${l#*=}"; return 0; }; done < "$1"; } 2> /dev/null   # <file> <key>: its first value
decl() { local f="${XDG_CONFIG_HOME:-$HOME/.config}/workflows/backends/$1.kv"; [ -f "$f" ] || f="$HERE/backends/$1.kv"; echo "$f"; }
load() { # the session's record, each key's first value
  local l k; local -A got=(); state="" step="" turns="" role="" backend="" model="" effort="" cwd="" player=""
  while IFS= read -r l || [ -n "$l" ]; do k=${l%%=*}; case $k in state|step|turns|role|backend|model|effort|cwd|player) [ -n "${got[$k]:-}" ] || { got[$k]=1; printf -v "$k" '%s' "${l#*=}"; } ;; esac; done < "$dir/session.kv"
} 2> /dev/null
whole() { cat > "$1.tmp.$$" && mv "$1.tmp.$$" "$1" || { echo "run: cannot write $1" >&2; exit 2; }; }   # <file>: what is read in, put in place at once, as run.sh writes its records
record() { printf 'state=%s\nstep=%s\nturns=%s\nrole=%s\nbackend=%s\nmodel=%s\neffort=%s\ncwd=%s\nname=%s\nplayer=%s\n' "$1" "$step" "$turns" "$role" "$backend" "$model" "$effort" "$cwd" "$(basename "$dir")" "$$" | whole "$dir/session.kv" || exit 2; }
give() { # <step> <input file>: the step's input, with the runner's turn-end constraint
  cp "$2" "$dir/input.$1.md" || exit 2
  { echo; cat "$HERE/turn-end.md"; } >> "$dir/input.$1.md" || exit 2
}
eval "$(sed -n '/^result_ok() {$/,/^}$/p' "$HERE/lib/wait.sh")"; valid() { result_ok "$dir"; }   # a result as run.sh judges one
out() { # <status> <reason> <state>: outcome.kv, the record, the printed line; rc 0 for done
  { printf 'step=%s\nstatus=%s\n' "$step" "$1"; [ -z "$2" ] || printf 'reason=%s\n' "$2"
    if [ "$1" = done ]; then printf 'result_fp=%s\n' "$(git hash-object --no-filters -- "$dir/result.kv")"
    else touch "$dir/screen.$turns.txt"; printf 'screen=%s\n' "$dir/screen.$turns.txt"; fi
    printf 'waited=0\nt=%s\n' "$(date +%s)"; } | whole "$dir/outcome.kv" || exit 2
  record "$3"; echo "$1${2:+ $2}"; [ "$1" = done ]
}
play() { # <line>: the scenario's next turn, in its own process; then the step's outcome
  local screen sig
  turns=$((turns + 1)); screen="$dir/screen.$turns.txt"; record running; rm -f "$dir/.dead"
  ( cd "$cwd" || exit 1; export DIR=$dir RUNNER=$HERE
    say() { printf '%s\n' "$*" >> "$screen"; }; result() { printf '%s\n' "$@" > "$DIR/result.kv"; }
    end_turn() { :; }; beat() { :; }; working() { :; }; quit() { : > "$DIR/.dead"; exit 0; }; turn() { :; }
    . "$model"; : > "$DIR/entered.$step"; turn "$turns" "$1" ) > /dev/null 2>&1   # entered: the turn has begun
  sig=$(printf '%b' "$(kv "$(decl "$backend")" sig.overloaded)")
  if [ -n "$sig" ] && grep -qE -- "$sig" "$screen" 2>/dev/null; then out overloaded "" held
  elif [ -e "$dir/.dead" ]; then if valid; then out done "" ended; else out failed dead ended; fi
  elif valid; then out done "" idle
  else out failed no_result ended; fi
}
case $CMD in
  start)
    [ ! -e "$dir/session.kv" ] || { echo "run: start: $dir already holds a session" >&2; exit 2; }
    mkdir -p "$dir"; role=${A[role]}; backend=${A[backend]}; model=${A[model]}; effort=${A[effort]:-}; cwd=${A[cwd]}; step=1; turns=0
    give 1 "${A[input]}"; record starting; play "Read and execute $dir/input.1.md" ;;
  continue)
    load; [ "$state" = idle ] || { echo "run: continue: the session is $state" >&2; exit 2; }
    for f in result outcome; do [ ! -e "$dir/$f.kv" ] || mv "$dir/$f.kv" "$dir/$f.$step.kv"; done   # the last step's, moved aside as run.sh does
    step=$((step + 1)); give "$step" "${A[input]}"; play "Read and execute $dir/input.$step.md" ;;
  wait)
    load
    case $state in
      held) play continue ;;
      starting|running|waiting)                    # a player still at it is waited for; one killed left no outcome
        while kill -0 "$player" 2>/dev/null; do case $(kv "$dir/session.kv" state) in starting|running|waiting) sleep 0.1 ;; *) break ;; esac; done
        load
        case $state in
          starting|running|waiting) if valid; then out done "" ended; else out failed dead ended; fi ;;
          *) echo "$(kv "$dir/outcome.kv" status)"; [ "$(kv "$dir/outcome.kv" status)" = done ] ;;
        esac ;;
      '') echo "run: wait: no session in $dir" >&2; exit 2 ;;
      *) echo "run: wait: no step is in progress in $dir (state $state)" >&2; exit 2 ;;
    esac ;;
  stop) [ ! -f "$dir/session.kv" ] || { load                 # as run.sh ends the pane: the player, and all it started, end first
      reap() { local c; for c in $(pgrep -P "$1" 2> /dev/null); do reap "$c"; done; kill "$1" 2> /dev/null; }
      if [ -n "$player" ] && [ "$player" != $$ ] && kill -0 "$player" 2> /dev/null; then reap "$player"; for i in $(seq 1 50); do kill -0 "$player" 2> /dev/null || break; sleep 0.1; done; fi
      record ended; } ;;
esac
