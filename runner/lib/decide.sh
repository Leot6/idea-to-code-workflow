#!/usr/bin/env bash
# decide.sh — what the runner does at one look at a session. decide reads the
# session record S, the look's observation O (wait.sh lists its fields), the
# loop's clocks L (tick, active, unknown, cpu_t) and the runner's numbers K,
# with the lines it may owe (cont, remind); it writes only S, L and ACT and
# does no I/O, so a table of looks tests it (self-check.sh, section decide).
# Its rules apply in order; the first that names an action ends the call.
#   ACT  done · fail <reason> · hand <status> [owe] · keys · enter · follow ·
#        wait, or screen · landed · remind · resume · type, then the look
#        decides again
# ev_seen is the line of the last event answered: a line typed or landed
# moves it to the typing mark, a line owed or a wait followed to the turn
# event it answers. Only a turn event after it counts. Sourced.

_active() { L[active]=${O[now]}; S[quiet_t]=""; L[unknown]=0; }      # the session moved
_owe() { S[pending]=$1; S[pending_kind]=line; S[typing]=""; [ "$2" = - ] || S[ev_seen]=${O[at]}; }    # <line> <turn answered>
_unwait() { local w=$(( O[now] - S[held_t] )); S[waited]=$(( ${S[waited]:-0} + w )); S[step_t]=$(( S[step_t] + w )); S[held_t]=""; }

decide() {
  local gap turn cls
  : "${S[pending]:=}" "${S[pending_kind]:=}" "${S[typing]:=}" "${S[reminded]:=}" "${S[quiet_t]:=}" \
    "${S[ev_seen]:=0}" "${S[retry_since]:=0}" "${S[started_t]:=${O[now]}}"
  # a gap far beyond the poll is the machine asleep or its clock set, not the
  # step stalling: a running step's clocks move with it, a followed wait's not
  gap=$(( O[now] - L[tick] )); L[tick]=${O[now]}
  if [ "${S[state]}" = running ] && [ "$gap" -gt $(( K[poll] * 10 + 30 )) ]; then
    S[step_t]=$(( S[step_t] + gap )); L[active]=$(( L[active] + gap ))
    [ -z "${S[quiet_t]}" ] || S[quiet_t]=$(( S[quiet_t] + gap ))
    [ "${S[retry_since]}" -eq 0 ] || S[retry_since]=$(( S[retry_since] + gap ))
    [ "${L[unknown]}" -eq 0 ] || L[unknown]=$(( L[unknown] + gap ))
    [ "${L[cpu_t]}" -eq 0 ] || L[cpu_t]=$(( L[cpu_t] + gap ))
  fi
  turn=-; [ "${O[at]}" -le "${S[ev_seen]}" ] || turn=${O[turn]}
  # a runner killed while it typed got the line there; settled before the pane
  # and the clock are judged, so work the session finished is not redone
  if [ -n "${S[pending]}" ] && [ -n "${S[typing]}" ] && [ "${O[got]}" = 1 ]; then
    S[ev_seen]=${S[typing]}; S[pending]=""; S[pending_kind]=""; S[typing]=""; ACT=landed; return
  fi
  # the pane is gone: a valid result is the step's unless its input never came
  if [ "${O[alive]}" = 0 ]; then
    [ "${S[state]}" != waiting ] || _unwait
    if [ "${S[pending_kind]}" != input ] && [ "${O[result]}" = 1 ]; then ACT=done; else ACT="fail dead"; fi
    return
  fi
  # a followed quota wait ends at the CLI's next turn event, or, its words gone
  # or past quota_wait, is handed back; its time is waited, not the step's
  if [ "${S[state]}" = waiting ]; then
    if [ "$turn" != - ]; then S[state]=running; ACT=resume
    elif [ -z "${O[screen]:-}" ]; then ACT=screen; return
    elif [ "${O[waiting]}" = 1 ] && [ $(( O[now] - S[held_t] )) -le "${K[quota_wait]}" ]; then ACT=wait; return
    else _owe "${K[cont]}" -; ACT="hand limit_unknown owe"; fi
    _unwait; return
  fi
  # complete: the input came, the result is valid, and the last turn event
  # since is a turn's end with nothing left running, however the turn ended;
  # then the time limit, so a step that finished while nobody watched is done
  if [ "${S[pending_kind]}" != input ] && [ "${O[result]}" = 1 ]; then
    case $turn in stop:0|stop:-|stopfail:*|interrupt) ACT=done; return ;; esac
  fi
  if [ $(( O[now] - S[step_t] )) -gt "${K[time_limit]}" ]; then ACT="fail time_limit"; return; fi
  cls=${O[screen]:-}
  if [ -z "$cls" ]; then ACT=screen; return; fi
  [ "$cls" = retrying ] || S[retry_since]=0
  [ "$cls" = unknown ] || L[unknown]=0
  # a turn the API ended is that stop, whatever the screen shows, once nothing
  # is owed and the screen is at rest: rate_limit is a quota limit,
  # server_error an overload; other classes and API errors shown fail the step
  if [ -z "${S[pending]}" ] && [ "$cls" != moving ]; then
    case $turn:$cls in
      stopfail:rate_limit:*) cls=quota ;;
      stopfail:server_error:*) cls=overloaded ;;
      stopfail:*|*:api) ACT="fail api"; return ;;
    esac
  fi
  # a dialog is answered with its declared keys, a bounded number of times; the
  # CLI's own retries are left alone, for a bounded time
  case $cls in
    dialog.*)
      if [ -z "${O[keys]}" ] || [ "${S[dialogs]:-0}" -ge "${K[dialog_max]}" ]; then ACT="fail screen"; return; fi
      S[dialogs]=$(( ${S[dialogs]:-0} + 1 )); _active; ACT=keys; return ;;
    retrying)
      [ "${S[retry_since]}" -ne 0 ] || S[retry_since]=${O[now]}
      if [ $(( O[now] - S[retry_since] )) -gt "${K[retry_wait]}" ]; then S[retry_since]=0; ACT="hand overloaded"; return; fi
      _active; ACT=wait; return ;;
  esac
  # a line typed stands in the input line until its Enter, a key of its own,
  # pressed once the line is seen there: a CLI reads keys that come together
  # as pasted text, and an Enter among them as a line break. With no turn
  # event since the line was typed, the text there is that line, whoever
  # looks on, also for the process that takes up a step whose runner was
  # killed between the two.
  if [ -n "${S[typing]}" ] && [ "${O[at]}" -le "${S[typing]}" ] && [ "$cls" = typed ]; then
    S[ev_seen]=${S[typing]}; S[pending]=""; S[pending_kind]=""; S[typing]=""; ACT=enter; return
  fi
  # a line owed is typed at an empty input line before any stop is answered:
  # a stop's words there belong to the turn before the line. Text before the
  # cursor with a client that can type is a person typing. A line that cannot
  # be typed yet leaves the session to the rules after the stops.
  if [ -n "${S[pending]}" ]; then
    case $cls in
      empty|quota|overloaded) ACT=type; return ;;
      typed) if [ "${O[person]}" = 1 ]; then ACT="hand operator"; return; fi ;;
    esac
  # unless the screen still moves: a stop; a turn a person interrupted; a
  # turn's end with no result, which brings one reminder
  elif [ "$cls" != moving ]; then
    case $cls:$turn in
      quota:*)      # followed when the CLI says it waits the limit out by itself
        if [ "${O[waiting]}" = 1 ]; then S[state]=waiting; S[held_t]=${O[now]}; [ "$turn" = - ] || S[ev_seen]=${O[at]}; ACT=follow; return; fi
        _owe "${K[cont]}" "$turn"; ACT="hand limit_unknown owe"; return ;;
      overloaded:*) _owe "${K[cont]}" "$turn"; ACT="hand overloaded owe"; return ;;
      *:interrupt) _owe "${K[cont]}" "$turn"; ACT="hand operator owe"; return ;;
      *:stop:0|*:stop:-)
        if [ -n "${S[reminded]}" ]; then ACT="fail no_result"; return; fi
        _owe "${K[remind]}" "$turn"; S[reminded]=1; ACT=remind; return ;;
    esac
  fi
  # no hook has reported since the start: the hooks did not load, or a start-up
  # dialog no declaration knows holds the CLI before them
  if [ "${O[events]}" = 0 ] && [ "$cls" != working ] && [ "$cls" != moving ] \
     && [ $(( O[now] - S[started_t] )) -ge "${K[hb_fresh]}" ]; then ACT="fail start"; return; fi
  # is anything moving? quiet on a screen nothing declares, or for the idle
  # limit, fails the step
  if [ "${O[moved]}" = 1 ]; then _active; ACT=wait; return; fi
  [ -n "${S[quiet_t]}" ] || S[quiet_t]=${L[active]}
  if [ "$cls" = unknown ]; then
    [ "${L[unknown]}" -ne 0 ] || L[unknown]=${O[now]}
    if [ $(( O[now] - L[unknown] )) -ge "${K[hb_fresh]}" ]; then ACT="fail screen"; return; fi
  fi
  if [ $(( O[now] - L[active] )) -gt "${K[idle_limit]}" ]; then ACT="fail idle"; return; fi
  ACT=wait
}
