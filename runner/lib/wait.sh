#!/usr/bin/env bash
# wait.sh — wait for a session to finish the step it was given, and say how it
# ended. Sourced by run.sh; it reads and writes the session record S.
#
# The first look comes at once, the next when a turn ends or a poll passes
# (nap). A look observes the session, asks decide (decide.sh, which holds the
# rules in their order) what to do and does it; the screen is read only when
# decide asks for it.
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/decide.sh"

# result_ok <session dir>: is result.kv valid (README.md, `result.kv`)?
result_ok() {
  local f="$1/result.kv"
  [ -s "$f" ] && [ -z "$(tail -c 1 "$f")" ] || return 1
  awk '/^[ \t]*(#|$)/ { next } $0 !~ /^[A-Za-z_][A-Za-z0-9_.-]*=/ { bad = 1 } index($0, "status=") == 1 && length($0) > 7 { ok = 1 } END { exit (bad || !ok) }' "$f"
}

# events_lines <dir>: the complete lines of `events` (README.md).
events_lines() {
  [ -f "$1/events" ] || return 0
  if [ -n "$(tail -c 1 "$1/events")" ]; then sed '$d' "$1/events"; else cat "$1/events"; fi
}
events_count() { events_lines "$1" | awk 'END { print NR }'; }

# line_sum <text>: the first 8 hex digits of the md5 of the text's bytes, as
# the prompt hook writes them for a line that reached the session.
line_sum() { printf '%s' "$1" | perl -MDigest::MD5=md5_hex -e 'local $/; print substr(md5_hex(<STDIN> // ""), 0, 8)'; }

# How many lines of the whole scrollback match a declared text. A stop the
# runner has already answered stays on screen; only a count that grew since
# then is a new stop.
_seen() { # <sig key> -> count
  local sig
  sig=$(decl_get "$DECL" "$1" 2>/dev/null) || { echo 0; return; }
  ses_history "${S[socket]}" "${S[name]}" | grep -cE "$sig" || true
}
_fresh() { # <name: quota|quota_wait|overloaded> -> rc 0 when the text appeared since it was last answered
  [ "$(_seen "sig.$1")" -gt "${S[seen_$1]:-0}" ]
}
_answered() { local n; for n in "$@"; do S[seen_$n]=$(_seen "sig.$n"); done; }

save_screen() { # <dir> -> the file it wrote, the screen of the session holding dir
  local f
  f="$1/screen.$(date +%s).txt"
  ses_capture "${S[socket]:-}" "${S[name]}" "$1" > "$f" 2>/dev/null || echo "(the screen could not be captured)" > "$f"
  printf '%s\n' "$f"
}

# outcome <dir> <status> [<reason>]: write outcome.kv, give the slot back.
# A failed step's live pane is ended first: releasing the slot or reporting
# failure while it still runs would let a fresh session write beside it.
outcome() {
  local dir=$1 status=$2 reason=${3:-} f="$1/outcome.kv.tmp.$$" screen=""
  if [ "$status" != "done" ]; then
    screen=$(save_screen "$dir")
    if [ "$status" = "failed" ] && [ -n "${S[pane_pid]:-}" ] && alive; then
      ses_end "${S[socket]:-}" "${S[name]}" "$dir" 2>/dev/null || ! alive \
        || die "failed step: could not end ${S[name]}; its slot stays held"
    fi
  fi
  {
    echo "step=${S[step]}"; echo "status=$status"
    [ -z "$reason" ] || echo "reason=$reason"
    if [ "$status" = "done" ]; then echo "result_fp=$(git hash-object --no-filters -- "$dir/result.kv")"
    else
      echo "screen=$screen"
      # the build the session runs on, beside the one its declaration was measured on
      [ -z "${S[cli]:-}" ] || echo "cli=${S[cli]}"
      decl_get "$DECL" measured 2>/dev/null | sed 's/^/measured=/'
    fi
    echo "waited=${S[waited]:-0}"
    echo "t=$(date +%s)"
  } > "$f" && mv "$f" "$dir/outcome.kv" || die "cannot write $dir/outcome.kv"
  case $status in
    done)   S[state]=idle ;;
    failed) S[state]=ended ;;
    *)      S[state]=held; S[held_t]=$(date +%s) ;;   # handed back with the step unfinished; `wait` takes it up again
  esac
  ses_save "$dir"
  slot_release "${S[backend]}" "$dir"
  OUTCOME="$status${reason:+ $reason}"
}

# owe <dir> <kind> <text>: the runner owes the session a line, `input` (a
# step's input) or `line` (continue, the reminder); decide has it typed.
owe() { S[pending]=$3; S[pending_kind]=$2; S[typing]=""; ses_save "$1"; }
continue_text() { decl_get "$DECL" continue_text 2>/dev/null || echo continue; }

# resume_clock: the step's clock did not run while the step was handed back,
# whichever process takes it up again. A followed wait goes on (decide ends it).
resume_clock() {
  [ -n "${S[held_t]:-}" ] && [ "${S[state]:-}" != waiting ] || return 0
  S[step_t]=$(( ${S[step_t]} + $(date +%s) - ${S[held_t]} )); S[held_t]=""
}

# nap <dir> <poll>: until a hook reports a turn's end, or one poll passes. tmux
# keeps one signal sent before the wait but two cancel, so a line written since
# the look began means a look at once. A timer on the channel bounds the wait.
nap() {
  local t
  [ "$(events_count "$1")" -eq "${LOOK_N:-0}" ] || return 0
  perl -MTime::HiRes=sleep -e 'sleep shift; exec @ARGV' "$2" tmux -S "${S[socket]}" wait-for -S "$1" > /dev/null 2>&1 & t=$!
  tmux -S "${S[socket]}" wait-for "$1" > /dev/null 2>&1 || sleep "$2"
  kill "$t" 2> /dev/null
}

# observe <dir>: what decide reads from the files and the processes: O[now]
# alive result; n, the complete lines of `events`; turn and at, the last turn
# event there (prompt, stop:<n running>, stopfail:<class>, interrupt; - and 0
# when none) and its line; got, the line owed came: a prompt after its typing
# mark with its checksum (a prompt the hook could not sum, "-", proves
# nothing); events, any line at all. The events are read before the result,
# so a turn's end a look sees comes with the result written before it.
observe() {
  local dir=$1 want=""
  O=([now]=$(date +%s) [alive]=0 [result]=0)
  ! ses_alive "${S[pane_pid]}" "${S[pane_start]}" "${S[server_pid]}" "${S[server_start]}" || O[alive]=1
  [ -z "${S[typing]:-}" ] || [ -z "${S[pending]:-}" ] || want=$(line_sum "${S[pending]}")
  read -r O[n] O[at] O[turn] O[got] < <(events_lines "$dir" | awk -v mark="${S[typing]:-0}" -v want="$want" '
    $2 == "event=prompt" { at = NR; t = "prompt"; if (want != "" && NR > mark + 0 && $3 == "sum=" want) got = 1 }
    $2 == "event=stop" { at = NR; t = "stop:" substr($3, 9) }
    $2 == "event=stopfail" { at = NR; t = "stopfail:" substr($3, 7) }
    $2 == "event=interrupt" { at = NR; t = "interrupt" }
    END { print NR, at + 0, (at ? t : "-"), got + 0 }')
  ! result_ok "$dir" || O[result]=1
  O[events]=$(( O[n] > 0 )); LOOK_N=${O[n]}
}

# look_screen: when decide asks, O[screen] (ses_class's word), person, keys,
# waiting (the CLI says it waits a quota limit out: a quota stop too) and
# moved: since the last look the events grew, or the process tree used enough
# cpu. A working session's text is its own, not a stop, and an answered stop
# stays on screen: only a stop's text that appeared since is a stop.
look_screen() {
  local cls cpu span floor
  cls=$(ses_screen "$DECL" "${S[socket]}" "${S[name]}")
  case $cls in
    working) _answered quota quota_wait overloaded ;;
    quota|quota_wait|overloaded) _fresh "$cls" || cls=empty ;;
  esac
  O[waiting]=0; [ "$cls" != quota_wait ] || { O[waiting]=1; cls=quota; }
  O[screen]=${cls:-unknown}; O[person]=0; O[keys]=""
  case $cls in
    typed) ! person_attached "${S[socket]}" "${S[name]}" || O[person]=1 ;;
    dialog.*) O[keys]=$(decl_get "$DECL" "act.$cls" 2>/dev/null) ;;
  esac
  O[moved]=0; [ "${O[n]}" -le "$last_n" ] || O[moved]=1; last_n=${O[n]}
  cpu=$(tree_cpu "${S[pane_pid]}"); case $cpu in ''|*[!0-9]*) cpu=$cpu_prev ;; esac
  span=$(( O[now] - L[cpu_t] )); [ "$span" -ge 1 ] || span=1
  floor=$(( span * clk * cpu_pct / 100 )); [ "$floor" -ge 1 ] || floor=1
  [ "$cpu_prev" -lt 0 ] || [ $(( cpu - cpu_prev )) -lt "$floor" ] || O[moved]=1
  cpu_prev=$cpu; L[cpu_t]=${O[now]}
}

# type_line <dir>: type the line owed; rc 0 typed. The events counted so far
# are written down first, and stay as the line's mark until its Enter is
# pressed (decide.sh): by it the line standing in the input line is known, to
# this process and to one that takes the step up if this one dies; once the
# line is typed those events are behind it. A step's input moves aside a
# result already there: the last step's tail. A line typed beside a stop's
# words answers every stop's words on screen.
type_line() {
  local dir=$1 mark
  mark=$(events_count "$dir")
  if [ "${S[pending_kind]}" = input ] && [ -e "$dir/result.kv" ]; then mv "$dir/result.kv" "$dir/result.before-step-${S[step]}.kv"; fi
  case ${O[screen]} in quota|overloaded) _answered quota quota_wait overloaded ;; esac
  S[typing]=$mark; ses_save "$dir"
  if ses_type "${S[socket]}" "${S[name]}" "${S[pending]}"; then S[ev_seen]=$mark; S[pending]=""; S[pending_kind]=""; else S[typing]=""; return 1; fi
}

# act <dir>: perform ACT. rc 1 once the step has its outcome.
act() {
  local dir=$1 status
  local -a keys
  case $ACT in
    done) outcome "$dir" done; return 1 ;;
    fail\ *) outcome "$dir" failed "${ACT#fail }"; return 1 ;;
    hand\ *)
      status=${ACT#hand }; status=${status% owe}
      outcome "$dir" "$status"; return 1 ;;
    keys) read -ra keys <<< "${O[keys]}"; ses_keys "${S[socket]}" "${S[name]}" "${keys[@]}" ;;   # an answer may be several keys
    enter) ses_keys "${S[socket]}" "${S[name]}" Enter ;;
    type) if type_line "$dir"; then O[screen]=""; else ACT=wait; fi ;;   # typed: the look reads the screen again, to see the line stand
    screen) look_screen ;;
    follow) locked ses_save "$dir"      # saved under the slots' lock before the notice: from here the wait closes its backend
      notify info limit.wait "${S[name]}: ${S[backend]} hit a quota limit; the CLI waits it out and goes on by itself" "${S[notify_cmd]:-}" || true ;;
    resume) _answered quota quota_wait ;;
  esac
  return 0
}

# _record: S as one string, to save it only when a look changed it.
_record() { local k; REC=""; for k in "${!S[@]}"; do REC+="$k=${S[$k]}"$'\n'; done; }

# wait_step <dir>: returns when the step has an outcome; OUTCOME holds it.
OUTCOME=""
wait_step() {
  local dir=$1 poll now clk cpu_pct last_n cpu_prev=-1 first=1 saved REC
  local -A O=() L=() K=()
  poll=$(cfg poll); clk=$(plat_clk_tck); cpu_pct=$(cfg cpu_busy_pct)
  K=([poll]=$(( ${poll%.*} + 0 )) [time_limit]=$(cfg time_limit) [hb_fresh]=$(cfg heartbeat_fresh) [idle_limit]=$(cfg idle_limit)
     [dialog_max]=$(cfg dialog_answers_max) [retry_wait]=$(cfg retry_wait) [quota_wait]=$(cfg quota_wait) [cont]=$(continue_text)
     [remind]="Write your result file $dir/result.kv now, as your input describes, then end your turn.")
  resume_clock; S[quiet_t]=""; ses_save "$dir"; _record; saved=$REC
  now=$(date +%s); L=([tick]=$now [active]=$now [unknown]=0 [cpu_t]=0); last_n=$(events_count "$dir")
  while :; do
    [ -n "$first" ] || nap "$dir" "$poll"; first=""
    observe "$dir"
    while :; do
      decide
      act "$dir" || return 0
      _record; [ "$REC" = "$saved" ] || { ses_save "$dir"; saved=$REC; }
      case $ACT in screen|landed|remind|resume|type) ;; *) break ;; esac
    done
  done
}
