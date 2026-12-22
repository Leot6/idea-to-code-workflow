#!/usr/bin/env bash
# self-check.sh — the runner's decisions as a table of looks, its other pure
# parts as units, and its mechanics in real tmux sessions on a tmux server of
# its own, driven against a script that stands in for an interactive CLI
# (self-check/fake-cli.sh). Machine state and configuration live in a
# temporary directory; nothing of this machine's is read or written.
# Exit: 0 every case as expected · 1 not.
set -uo pipefail
export LC_ALL=C
unset TMUX TMUX_PANE      # a hook the suite runs itself must not wake anything on a person's tmux server
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
ROOT=$(cd "$HERE/.." && pwd)
SECTIONS=(decide events screens units wake start process continue background stops quota person dialogs adopt typing stop names concurrent notice declarations stand-in)
WEIGHTS=(1 1 1 2 3 3 3 4 3 4 6 5 4 5 5 8 6 10 1 1 1)
. "$ROOT/tools/section.sh"
section_cli runner "$@"
R="$HERE/run.sh"
. "$HERE/lib/tmux.sh"     # with platform.sh, which on macOS puts the stand-in for `timeout` on PATH
command -v tmux > /dev/null || { echo "runner self-check: SKIPPED, tmux is not installed"; exit 0; }

T=$(mktemp -d "${TMPDIR:-/tmp}/runner-check.XXXXXX") || exit 1
T=$(cd "$T" && pwd -P)
SOCK="wfcheck$$"
# the server is ended and its socket file, which tmux can leave behind, removed
trap 'suite_cleanup "$T" "$SOCK"' EXIT
export XDG_CONFIG_HOME="$T/config" XDG_STATE_HOME="$T/state"
C="$XDG_CONFIG_HOME/workflows"; STATE="$XDG_STATE_HOME/workflows/runner"
TOPIC="$T/topic-x"
mkdir -p "$C/backends" "$TOPIC/sessions" "$T/cwd" "$T/bin"
cp "$HERE/self-check/fake.kv" "$HERE/self-check/fake.hooks.json" "$C/backends/"
# a backend whose CLI is not installed
sed -e 's|^cmd.launch=.*|cmd.launch=/nonexistent/cli {prompt}|' -e 's|^cmd.version=.*|cmd.version=/nonexistent/cli --version|' "$HERE/self-check/fake.kv" > "$C/backends/absent.kv"
echo "read this" > "$T/input"; echo "read this next" > "$T/input2"
printf '#!/bin/sh\necho "$NOTIFY_LEVEL $1 $2" >> "%s/notified"\n' "$T" > "$T/notify.sh"; chmod +x "$T/notify.sh"
printf '#!/bin/sh\necho "$NOTIFY_LEVEL $1" >> "%s/notified2"\n' "$T" > "$T/notify2.sh"; chmod +x "$T/notify2.sh"
# the clock the runner reads can be moved forward: `date +%s` adds the seconds in $T/clock
printf '#!/bin/sh\nif [ "$#" -eq 1 ] && [ "$1" = +%%s ]; then echo $(( $(/bin/date +%%s) + $(cat "%s/clock") )); else exec /bin/date "$@"; fi\n' "$T" > "$T/bin/date"
chmod +x "$T/bin/date"; echo 0 > "$T/clock"; export PATH="$T/bin:$PATH" FAKE_CLI_PATH="$T/bin"
# <seconds>: the clock moves on, in one rename; more than 30 at once is a jump (poll 0.3), a machine that slept
tick() { echo $(( $(cat "$T/clock") + $1 )) > "$T/clock.new" && mv "$T/clock.new" "$T/clock"; }

conf() { # <key=value>... : the machine configuration for the cases that follow
  { printf 'poll=0.3\nheartbeat_fresh=2\nidle_limit=6\ntime_limit=60\nretry_wait=2\ndialog_answers_max=2\n'
    printf 'tmux_socket=%s\nnotify.cmd=%s\n' "$SOCK" "$T/notify.sh"; } > "$C/runner.kv.base"
  { printf '%s\n' "$@"; cat "$C/runner.kv.base"; } > "$C/runner.kv"
}
conf

N=0; D=""; SC=""
kv() { sed -n "s/^$2=//p" "$1" 2>/dev/null; }                     # <file> <key>
lsum() { bash -c '. "$1/lib/tmux.sh"; . "$1/lib/wait.sh"; line_sum "$2"' _ "$HERE" "$1"; }   # <text> -> the runner's checksum of it
inputs() { sed -n "${1}p" "$D/fake.inputs" 2>/dev/null; }           # <n> -> the n-th line the stand-in received
sname() { kv "$D/session.kv" name; }                               # the case's tmux session, as the runner named it
gone() { ! tmux -L "$SOCK" has-session -t "=$(sname)" 2>/dev/null; }
scenario() { # [<scenario>]: a new case, its scenario given or read from standard input
  set -e  # a scenario that cannot be written must stop this section
  N=$((N + 1)); D="$TOPIC/sessions/c$N"; SC="$T/scenario.$N"
  if [ $# -gt 0 ]; then printf '%s\n' "$1" > "$SC"; else cat > "$SC"; fi
  set +e
}
start() { run timeout "${1:-150}" "$R" start "$D" --topic "$TOPIC" --role tester --backend "${BACKEND:-fake}" --model "$SC" --effort low --cwd "$T/cwd" --input "$T/input"; }
bg_start() { # the runner in the background: its output in $D.log, its pid in $D.pid, its exit code in $D.rc
  ( "$R" start "$D" --topic "$TOPIC" --role tester --backend fake --model "$SC" --effort low --cwd "$T/cwd" --input "$T/input" > "$D.log" 2>&1 &
    echo $! > "$D.pid"; wait $!; echo $? > "$D.rc" ) 2> /dev/null &
}
until_true() { # <seconds> <command>... : rc 0 as soon as the command succeeds
  local i=0 max=$(( $1 * 10 )); shift
  while ! "$@" 2>/dev/null; do i=$((i + 1)); [ "$i" -lt "$max" ] || return 1; sleep 0.1; done
}
polled() { # the runner looked since the turn ended: quiet seen, the stand-in pulsed, quiet cleared at its next look
  [ -e "$D/outcome.kv" ] && return 0
  [ -e "$D/pulse" ] || { grep -q '^quiet_t=[0-9]' "$D/session.kv" && : > "$D/pulse"; return 1; }
  ! grep -q '^quiet_t=[0-9]' "$D/session.kv"
}
finished() { [ -e "$D.rc" ]; }
state_is() { [ "$(kv "$D/session.kv" state)" = "$1" ]; }
events_are() { [ "$(grep -c ' event=stop' "$D/events" 2>/dev/null)" -eq "$1" ]; }    # <n> turn ends so far
typed() { ses_nobody -L "$SOCK"; tmux -L "$SOCK" send-keys "${NOBODY[@]}" -t "=$(sname):" -l -- "$1"; }   # text into the input line, no Enter
has_client() { [ -n "$(tmux -L "$SOCK" list-clients -t "=$(sname):" -F x 2>/dev/null)" ]; }
attach() { # [-r] : a client on a terminal of its own, attached to the case's session; a FAIL when none comes
  local c="tmux -L $SOCK attach $* -t '=$(sname)'"
  # its input stays open and silent: an input that ends would reach the session as end-of-file
  if [ "$(uname -s)" = Darwin ]; then ( sleep 60 | TERM=xterm-256color script -q /dev/null bash -c "$c" > /dev/null 2>&1 & )
  else ( sleep 60 | TERM=xterm-256color script -qc "$c" /dev/null > /dev/null 2>&1 & ); fi
  until_true 10 has_client || { OUT="no client could be attached to the session"; no "a client${1:+ that only looks} at the session: the case could not run"; return 1; }
}
kill_runner() { kill -9 "$(cat "$D.pid")" 2>/dev/null; until_true 5 finished; }   # the process waiting on the case's session, as a crash would
running_on() { sed -n "s/^  $1  *\([0-9]* of [0-9]*\) running.*/\1/p" <<< "$OUT"; }   # <backend> -> "<n> of <limit>", from its row of the panel run last

if section decide; then
echo "what the runner decides at one look"
. "$HERE/lib/decide.sh"
# One look per line: <actions> | <record> | <observation> | <after the look> |
# what it pins. <actions> are all decide names within the look, the record
# changed between them as wait.sh's act would. A line that starts with "+" is
# the next look: record, clocks and limits carry over. Unlisted: a running
# step, nothing owed, clocks well inside the limits; a live pane, no valid
# result, one event, no turn since ev_seen, nothing moved; the screen, once
# asked for, empty and with no words that the CLI waits. owe= names the line
# owed, mark= its typing mark; a time may be written from now.
NOW=100000
val() { V=$1; [[ $V != now* ]] || V=$NOW${V#now}; [[ ! $V =~ ^[0-9]+([+-][0-9]+)*$ ]] || V=$((V)); }
put() { # <name=value>...: each into the record, the look, the screen, the loop's clocks or the limits
  local f k
  for f in "$@"; do
    k=${f%%=*}; val "${f#*=}"
    case $k in
      owe) S[pending_kind]=$V; S[pending]=${V:+the $V owed} ;;
      mark) S[typing]=$V ;;
      now|alive|result|n|turn|at|got|events|moved) O[$k]=$V ;;
      screen|person|keys|waiting) P[$k]=$V ;;
      tick|active|unknown|cpu_t) L[$k]=$V ;;
      poll|time_limit|hb_fresh|idle_limit|dialog_max|retry_wait) K[$k]=$V ;;
      *) S[$k]=$V ;;
    esac
  done
}
declare -A S L K O P
while IFS='|' read -r want rec obs after label; do
  read -r want <<< "$want"; read -r label <<< "$label"
  if [ "${want:0:1}" != + ]; then
    S=([state]=running [step]=1 [step_t]=$((NOW - 60)) [started_t]=$((NOW - 60)) [ev_seen]=0)
    L=([tick]=$((NOW - 1)) [active]=$((NOW - 1)) [unknown]=0 [cpu_t]=$((NOW - 1)))
    K=([poll]=15 [time_limit]=18000 [hb_fresh]=120 [idle_limit]=1800 [dialog_max]=5 [retry_wait]=900 [quota_wait]=90000 [cont]=continue [remind]=remind)
  fi
  want=${want#+ }
  O=([now]=$NOW [alive]=1 [result]=0 [n]=1 [turn]=- [at]=0 [got]=0 [events]=1 [moved]=0); P=()
  put $rec $obs
  [ "${O[turn]}" = - ] || [ "${O[at]}" -gt 0 ] || O[at]=1
  [ "${O[n]}" -ge "${O[at]}" ] || O[n]=${O[at]}
  got=""
  for i in 1 2 3 4; do
    decide; got+="${got:+,}$ACT"
    case $ACT in
      screen) O[screen]=${P[screen]:-empty}; O[person]=${P[person]:-0}; O[keys]=${P[keys]:-}; O[waiting]=${P[waiting]:-0} ;;
      landed|remind|resume) ;;
      type) S[ev_seen]=${O[n]}; S[pending]=""; S[pending_kind]=""; S[typing]=${O[n]}; break ;;   # the line typed; its Enter is a look of its own
      *) break ;;
    esac
  done
  for f in $after; do
    k=${f%%=*}; val "${f#*=}"; want+=" $k=$V"
    case $k in owe) got+=" owe=${S[pending_kind]}" ;; tick|active|unknown|cpu_t) got+=" $k=${L[$k]}" ;; *) got+=" $k=${S[$k]:-}" ;; esac
  done
  is "$label" "$got" "$want"
done <<'EOF'
done | | alive=0 result=1 | | a pane gone with a valid result is done
fail dead | | alive=0 | | a pane gone with no result fails dead
fail dead | owe=input | alive=0 result=1 | | a result there before the step's input was typed is not the step's
done | | turn=stop:0 result=1 | | a turn's end with nothing running and a valid result completes the step
done | | turn=stop:- result=1 | | so does one on a backend that lists no background tasks
screen,wait | | turn=stop:1 result=1 | | a turn's end with a background task still running does not
screen,wait | | turn=prompt result=1 | | nor does a turn's end followed by another turn, a wake's or a person's
screen,wait | | result=1 | | nor does a result alone
screen,type | owe=input | turn=stop:0 result=1 | | with the input still owed, the last step's tail is not this step's end: the input is typed
done | step_t=now-18001 | turn=stop:0 result=1 | | a step found complete late is done, not over time
fail time_limit | step_t=now-18001 | | | a step past its time limit fails
fail time_limit | owe=input step_t=now-18001 | screen=working | | so does one whose input could never be typed
done | step_t=now-18001 | alive=0 result=1 | | a pane gone with a valid result is done however late
screen,wait | step_t=now-3760 quiet_t=now-3730 tick=now-3700 | | step_t=now-60 quiet_t=now-30 | a clock jump is neither work nor silence: the step's clocks move with it
screen,hand limit_unknown owe | | turn=stopfail:rate_limit | pending=continue | a limit the API reported, with no result, is handed back, continue owed
screen,hand limit_unknown owe | | turn=stopfail:rate_limit at=7 waiting=0 | pending=continue ev_seen=7 | a limit is not followed unless the CLI says it waits it out by itself
screen,follow | | turn=stopfail:rate_limit at=7 screen=quota waiting=1 | state=waiting held_t=now ev_seen=7 owe= | when it says so, the wait is followed from now, the stop answered, nothing typed
+ screen,wait | | turn=stopfail:rate_limit at=7 screen=quota waiting=1 | state=waiting ev_seen=7 | the stop the wait answered is not the CLI going on
+ resume,done | | now=now+600 turn=stop:0 at=9 n=9 result=1 | ev_seen=7 waited=600 | its next turn is, and a step the CLI finished by itself is done
resume,screen,wait | state=waiting held_t=now-100 | turn=prompt | state=running waited=100 step_t=now+40 | a turn event ends a wait, whose time is the outcome's and not the step's
screen,wait | state=waiting held_t=now-100 | screen=quota waiting=1 | state=waiting held_t=now-100 owe= | nothing is typed into the CLI's own wait
screen,hand limit_unknown owe | state=waiting held_t=now-100 | | pending=continue | the CLI's words gone, the step is handed back
screen,hand limit_unknown owe | state=waiting held_t=now-90001 | screen=quota waiting=1 | pending=continue waited=90001 | and so is a wait past quota_wait, all of it waited
fail dead | state=waiting held_t=now-100 | alive=0 | waited=100 held_t= | a pane gone during a wait fails the step, its wait counted
screen,wait | state=waiting held_t=now-100 step_t=now-18001 | screen=quota waiting=1 | | the step's time limit does not run during a wait
screen,hand limit_unknown owe | state=waiting held_t=now step_t=now-50000 tick=now | now=now+90100 screen=quota waiting=1 | waited=90100 step_t=now+40100 | a clock jump during a wait is part of it: the bound holds, and all of it is waited
screen,hand overloaded owe | | turn=stopfail:server_error | pending=continue | an overload the API reported is handed back as overloaded
screen,fail api | | turn=stopfail:model_not_found | | any other error the API reported fails the step
screen,hand overloaded owe | | turn=stopfail:server_error screen=retrying | pending=continue | the API's report that it ended the turn wins over retry words left on screen
done | | turn=stopfail:server_error result=1 | | a turn the API ended after the result was written completes the step
done | | turn=stopfail:model_not_found result=1 | | whatever the API's error
screen,hand limit_unknown owe | | turn=prompt screen=quota | pending=continue | a quota limit's words on screen hand the step back
screen,hand overloaded owe | | turn=prompt screen=overloaded | pending=continue | so do an overload's, with no event that reports it
screen,hand overloaded owe | | turn=stop:0 screen=overloaded | pending=continue | an overload ended by a plain turn's end is handed back, not reminded
screen,fail api | | turn=prompt screen=api | | an API error the backend shows only on screen fails the step at once
screen,type | owe=line | turn=stopfail:rate_limit | | a line owed is typed before the stop of the turn before it is answered
screen,type | owe=input | turn=stop:0 screen=overloaded | | an input is typed beside a stop's words, which belong to the turn before it
screen,type | owe=input | | | an input owed is typed at an empty input line
screen,hand operator | owe=input | screen=typed person=1 | owe=input | text before the cursor with a client that can type hands the step back, the input still owed
screen,wait | owe=input | screen=typed | owe=input | with only clients that look nothing is typed over the text, and nothing handed back
screen,wait | owe=input | screen=working | owe=input | nothing is typed into a working session
screen,fail idle | owe=input active=now-1801 | screen=typed | | a line that cannot be typed leaves a quiet session to the idle limit
landed,screen,wait | owe=input mark=4 | got=1 n=6 | ev_seen=4 owe= | a line whose prompt came after its typing mark with its checksum is not typed again
landed,done | owe=input mark=4 | alive=0 result=1 got=1 n=6 | owe= | it is settled before a pane that has since ended is judged
landed,done | owe=input mark=4 step_t=now-18001 | got=1 turn=stop:0 at=6 n=6 result=1 | | and before the time limit
screen,type | owe=input mark=4 | n=4 | | a line whose prompt never came is typed
screen,type | owe=input mark=4 | turn=prompt at=5 n=5 | | so is one when the prompt after its mark is another line's: a person's, a wake's
screen,enter | mark=4 n=4 | screen=typed | typing= ev_seen=4 | a line typed stands in the input line until its Enter, a key of its own: pressed once the line is seen there
screen,enter | owe=input mark=4 ev_seen=2 | n=4 screen=typed | typing= ev_seen=4 owe= | a runner killed between a line and its Enter left the line there: the process that takes the step up presses it
screen,enter | mark=4 n=4 | screen=typed person=1 | typing= | a client that can type does not hold the Enter back: the line there is the runner's
screen,wait | mark=4 n=6 | turn=prompt at=5 screen=typed | typing=4 | text there after a turn event since the line was typed is not the line
screen,wait | mark=4 n=4 | screen=moving | typing=4 | a line still being drawn is not sent yet
screen,remind,type | | turn=stop:0 at=9 | reminded=1 ev_seen=9 owe= | a turn's end with no result brings one reminder, typed at once
screen,fail no_result | reminded=1 | turn=stop:0 | | a second fails the step
screen,wait | | turn=stop:0 screen=moving | reminded= owe= | no reminder while the screen still moves
screen,wait | | turn=stopfail:server_error screen=moving | owe= | nor a hand-back
screen,hand operator owe | | turn=interrupt at=5 n=6 | ev_seen=5 pending=continue | a turn a person interrupted, with no result, is handed back, continue owed
done | | turn=interrupt result=1 | | with a valid result it completes the step
screen,wait | retry_since=now-500 | | retry_since=0 | the back-off clock ends when the retries leave the screen
screen,hand overloaded | retry_since=now-901 | screen=retrying | retry_since=0 | the CLI's own retries past their limit hand the step back
screen,wait | quiet_t=now-30 retry_wait=60 | screen=retrying | retry_since=now quiet_t= | retries start the back-off clock, and nothing is typed into them
+ screen,hand overloaded | | now=now+61 screen=retrying | | which they outlast
screen,fail screen | | screen=dialog.odd | | a dialog with no declared answer fails the step
screen,keys | dialog_max=2 | screen=dialog.trust keys=Enter | dialogs=1 | a declared dialog is answered, and the answer counted
+ screen,keys | | screen=dialog.trust keys=Enter | dialogs=2 | up to the limit
+ screen,fail screen | | screen=dialog.trust keys=Enter | | past which the dialog fails the step
screen,keys | owe=input | screen=dialog.trust keys=Enter | dialogs=1 owe=input | a dialog while an input is owed is answered first
+ screen,type | | | dialogs=1 | then the input is typed
done | | turn=stop:0 result=1 screen=dialog.trust | | completion is judged before the screen is read
screen,fail start | started_t=now-120 | n=0 events=0 | | no hook's report two minutes after the start fails it
screen,wait | started_t=now-120 | n=0 events=0 screen=working | | unless the session is working
screen,wait | quiet_t=now-30 | moved=1 | quiet_t= active=now | a session that moved is not quiet
screen,wait | | | quiet_t=now-1 | one that did not is quiet since it last moved
screen,fail idle | active=now-1801 | | | quiet for the idle limit fails the step
screen,wait | | screen=unknown | unknown=now | a quiet screen nothing declares is not failed at the first look
screen,fail screen | unknown=now-120 | screen=unknown | | but after two minutes
EOF

fi; section_end
if section events; then
echo "what the hook writes, and what a look reads from it"
E="$T/hook"; mkdir -p "$E"
ev() { printf '%s' "$1" | bash "$HERE/hooks/event.sh" "$E" "${@:2}"; }      # <payload> <kind> [--json]
said() { perl -MJSON::PP -e 'print JSON::PP->new->encode({ hook_event_name => "UserPromptSubmit", prompt => $ARGV[0] })' "$1"; }   # as a CLI sends a line
ev '{"hook_event_name":"Stop","background_tasks":[{"id":"b1","type":"shell","status":"running"}]}' stop
ev '{"hook_event_name":"Stop","background_tasks":[{"id":"a1","type":"subagent","status":"running"},{"id":"a0","type":"subagent","status":"done"}]}' stop
ev '{"hook_event_name":"Stop","background_tasks":[]}' stop; j=$(ev '{"hook_event_name":"Stop"}' stop --json); ev 'not json' stop
ev '{"hook_event_name":"StopFailure","error":"model_not_found"}' stopfail; ev '' stopfail
ev '{"hook_event_name":"StopFailure","error":"max_output_tokens","agent_id":"a1"}' stopfail; j="$j $(ev '{"hook_event_name":"Stop","agent_id":"a1"}' stop --json)"   # a sub-agent's own
ev '{"hook_event_name":"StopFailure","error":"api_error","agent_id":null}' stopfail; ev '{"hook_event_name":"UserPromptSubmit","prompt":"go on","agent_id":"a1"}' prompt   # no sub-agent's: a name that is none, a line that came
w1="Read and execute /a/input.2.md"; w2="continue $(printf '\303\251\346\227\245')"     # the second has bytes beyond ASCII
ev "$(said "$w1")" prompt; ev "$(said "$w2")" prompt
ev '{"hook_event_name":"UserPromptSubmit","prompt":"\u4e00\u4e8c"}' prompt; ev 'garbage' prompt; ev '' tool; j="$j $(ev '' interrupt --json)"
k=$(ev '{"hook_event_name":"PreCompact","trigger":"auto"}' compact)
is "each event is one typed line, a task left running counts whatever it is, a sub-agent's own turn is not the session's, and a prompt's checksum is the runner's for the text sent" "$(cut -d' ' -f2- "$E/events" | tr '\n' '|')" \
  "event=stop running=1|event=stop running=1|event=stop running=0|event=stop running=-|event=stop running=-|event=stopfail error=model_not_found|event=stopfail error=unknown|event=stopfail error=api_error|event=prompt sum=$(lsum "go on")|event=prompt sum=$(lsum "$w1")|event=prompt sum=$(lsum "$w2")|event=prompt sum=-|event=prompt sum=-|event=tool|event=interrupt|"
is "a hook asked for JSON prints an empty object, for a sub-agent's event too" "$j" "{} {} {}"
is "before a compaction the hook reports nothing (the events above) and prints instructions for the summary" "$([ -n "$k" ] && echo printed)" printed
# a look reads the last turn event and its line, and whether the line owed
# came: a prompt after the typing mark (2) with the line's checksum
look() { bash -c '. "$1/lib/tmux.sh"; . "$1/lib/wait.sh"; declare -A S=([typing]=2 [pending]=continue [pane_pid]=0 [pane_start]=0 [server_pid]=0 [server_start]=0) O=()
  observe "$2"; echo "${O[n]} ${O[turn]}@${O[at]} got=${O[got]}"' _ "$HERE" "$T/look"; }
mkdir -p "$T/look"; s=$(lsum continue)
printf 't=1 event=prompt sum=%s\nt=1 event=stop running=0\nt=1 event=prompt sum=-\nt=1 event=prompt sum=%s\nt=1 event=tool\n' "$s" "$(lsum other)" > "$T/look/events"; l1=$(look)
printf 't=1 event=prompt sum=%s\nt=1 event=stop running=2\n' "$s" >> "$T/look/events"; l2=$(look)
printf 't=1 event=stopfail error=x\n' >> "$T/look/events"; l3=$(look)
printf 't=1 event=interrupt\nt=1 event=stop running=0' >> "$T/look/events"; l4=$(look)
is "the line owed came only by a prompt after its mark with its checksum, not one before it, another line's or one the hook could not sum" "$l1 | $l2" "5 prompt@4 got=0 | 7 stop:2@7 got=1"
is "the last turn event is the turn, and an unterminated last line is not read" "$l3 | $l4" "8 stopfail:x@8 got=1 | 9 interrupt@9 got=1"
mkdir -p "$T/race"; echo "t=1 event=prompt sum=-" > "$T/race/events"      # the session ends its turn just after a look read its result
r=$(bash -c '. "$1/lib/tmux.sh"; . "$1/lib/wait.sh"; declare -A S=([pane_pid]=0 [pane_start]=0 [server_pid]=0 [server_start]=0) O=()
  result_ok() { echo status=done > "$1/result.kv"; echo "t=1 event=stop running=0" >> "$1/events"; return 1; }; observe "$2"; echo "${O[result]} ${O[turn]}"' _ "$HERE" "$T/race")
is "a look reads the events before the result, so a turn's end it sees comes with the result written before it" "$r" "0 prompt"
tmux -L "${SOCK}e" new-session -d "sleep 30"; P=$(tmux -L "${SOCK}e" display-message -p '#{socket_path}')
( timeout 5 tmux -S "$P" wait-for "$E"; echo $? > "$T/woke" ) &
printf '{}' | TMUX="$P,1,0" bash "$HERE/hooks/event.sh" "$E" stopfail
until_true 6 test -s "$T/woke"; is "a turn the API ended wakes the runner waiting on its session, on the server TMUX names" "$(cat "$T/woke" 2>/dev/null)" 0
tmux -S "$P" kill-server; rm -f "$P"

fi; section_end
if section screens; then
echo "what a screen is read as"
# One screen per line: <class> | <first capture> | <second, = when the same> |
# <cursor x y> | what it pins. The stand-in's declaration: "> " is its input
# line, "Working..." its working text.
while IFS='|' read -r want f1 f2 cur label; do
  read -r want <<< "$want"; read -r f1 <<< "$f1"; read -r f2 <<< "$f2"; read -r label <<< "$label"
  f1=$(printf '%b' "$f1"); if [ "$f2" = = ]; then f2=$f1; else f2=$(printf '%b' "$f2"); fi
  is "$label" "$(ses_class "$HERE/self-check/fake.kv" "$f1" "$f2" $cur)" "$want"
done <<'EOF'
empty | > go\nsaid\n> | = | 2 2 | an empty input line
typed | > go\n> half a sentence | = | 16 1 | text before the cursor is typed in
empty | > go\n> try: explain this file | = | 2 1 | a suggestion drawn after the cursor is not
typed | > go\nstill printing | = | 0 2 | with the cursor on no input line, the last one tells
working | > go\nsaid\nWorking...\n> | = | 2 3 | the working text in the last line with text above the input line
working | > go\nthe log says: Do you trust this folder\nWorking...\n> | = | 2 3 | a dialog's words in a working session's transcript are not a dialog
dialog.trust | > go\nWorking...\nDo you trust this folder? | = | 0 3 | a dialog under a working text left on screen is
empty | > go\nWorking...\nthat was the log I read\n> | = | 2 3 | the working text further up the transcript is not the present state
empty | > go\nwhat I saw in the log was: Working...\n> | = | 2 2 | nor a last line that only holds the working words
retrying | > go\nRetrying in 5 seconds | = | 0 2 | the CLI's own retries
quota | > go\nquota used up\n> | = | 2 2 | a quota limit's words beside an empty input line
overloaded | > go\nAPI Error: 529 Overloaded\n> | = | 2 2 | an overload's, a space in its pattern written as a byte
api | > go\nthe API failed: no such model\n> | = | 2 2 | and an API error's
typed | > go\nquota used up\n> continue | = | 10 2 | not beside an input line that holds text
moving | > go\nsaid\n> | > go\nsaid more\n> | 2 2 | a change above the input line is output flowing
empty | > go\n> \nstatus 1 | > go\n> \nstatus 2 | 2 1 | the status line under the input line is not
unknown | a screen of no declared shape | = | 0 1 | no input line and nothing declared
EOF
frames_differ "" "x" "y" && ok "without a declared input line, any change is output flowing" || no "without a declared input line, any change is output flowing"
f=$'■ {"detail":"the request was refused"}\n\n› Ask Codex to do anything'      # as a live codex session showed its API error, the words neutral
is "the codex declaration the runner ships reads that screen as an API error" "$(ses_class "$HERE/backends/codex.kv" "$f" "$f" 2 2)" api

fi; section_end
if section units; then
echo "results, the step clock, slots, cpu and the machine lock"
. "$HERE/lib/wait.sh"; RUNNER_ROOT=$HERE; . "$HERE/lib/machine.sh"; . "$HERE/lib/panel.sh"
U="$T/units"; mkdir -p "$U" "$STATE/slots/fake"
v=""; for body in 'status=done\n' 'status=done\nwords, not key=value\n' 'note=finished\n' 'status=done' ''; do printf "$body" > "$U/result.kv"; result_ok "$U" && v+=1 || v+=0; done
is "a result is valid only when every line is key=value, the last one ends and status is set" "$v" "10000"
v=$( tmux() { case "$*" in (-V) echo "tmux 3.8" ;; ("-L old "*) echo 3.3a ;; ("-L new "*) echo 3.4 ;; ("-L next "*) echo next-3.9 ;; ("-L src "*) echo master ;; esac; }   # a client newer than its servers
  for s in old new old next src gone; do ses_nobody -L "$s"; printf '%s;' "${NOBODY[*]:-none}"; done )
is "send-keys names no client only where the server takes -c: its own version decides, asked per server" "$v" "none;-c nobody;none;-c nobody;-c nobody;none;"
declare -A S=([step_t]=100 [held_t]=$(( $(date +%s) - 50 )))
resume_clock; is "the time a step was handed back is taken out of its clock" "$(( S[step_t] >= 150 && S[step_t] <= 152 )) ${S[held_t]}" "1 "
held() { mkdir -p "$U/$1"; printf 'state=%s\nheld_t=%s\n' "$2" $(( $(date +%s) - $(cfg quota_wait) + $3 )) > "$U/$1/session.kv"; printf 'dir=%s\npid=%s\nstart=%s\n' "$U/$1" "${5:-$$}" "${6:-$(plat_starttime $$)}" > "$STATE/slots/fake/$4"; }   # <dir> <state> <s> <slot> [<pid> <start>]: a session in that slot whose wait, if it waits, ends s seconds from now; its runner this shell unless given
held w1 waiting 600 1; is "a session's quota wait keeps every other caller out: new, running or held" "$(for d in new running held; do _slot_try fake "$U/$d" 3; printf '%s ' $?; done)" "2 2 2 "
_slot_try fake "$U/w1" 3; is "the session itself takes up its own slot through that wait" "$? $(kv "$STATE/slots/fake/1" dir)" "0 $U/w1"
held w2 waiting 300 2; held x running 900 3; is "of two waits the later bound holds, and a session that is not waiting closes nothing" "$(closed_until fake)" $(( $(kv "$U/w1/session.kv" held_t) + $(cfg quota_wait) ))
held w1 waiting 600 1 999999 1; held w2 waiting -1 2; n=$(slots_in_use fake); closed_until fake; r=$?
_slot_try fake "$U/a" 3; is "a wait whose session no longer holds its slot closes nothing, nor one past its bound; that slot is not counted as running and is taken" "$r $n $? $(kv "$STATE/slots/fake/1" dir)" "1 2 0 $U/a"
moved() { bash -c '. "$1/lib/tmux.sh"; . "$1/lib/wait.sh"; ses_screen() { echo empty; }; tree_cpu() { echo "$c"; }; declare -A S=() O=([n]=1 [now]=100) L=([cpu_t]=0)
  last_n=1 cpu_prev=-1 clk=100 cpu_pct=25 c=0; look_screen; O[now]=110; c=$2; look_screen; echo "${O[moved]}"' _ "$HERE" "$1"; }   # <ticks used in the 10 s since>
is "with no new event, cpu the process tree used since the last look is movement from a quarter of a core up" "$(moved 249) $(moved 250)" "0 1"
# exited children's cpu is the parent's: work made of short processes is work
if [ "$(uname -s)" = Darwin ]; then ok "(SKIP: on macOS the runner's ps total can lose an exited child's cpu; not asserted)"; else
( sleep 0.2; for i in 1 2; do perl -e 'my $i = 0; $i++ while $i < 4e7'; done; : > "$U/spent"; until [ -e "$U/go" ]; do sleep 0.1; done ) & p=$!
c0=$(tree_cpu "$p"); until_true 30 test -e "$U/spent"; c1=$(tree_cpu "$p"); : > "$U/go"
[ $(( c1 - c0 )) -ge $(( $(plat_clk_tck) * 4 / 10 )) ] && ok "the cpu of a process tree counts the children that have exited" \
  || { OUT="ticks before $c0, after $c1"; no "the cpu of a process tree counts the children that have exited"; }
fi
( locked sh -c ': > "$1/held"; sleep 1' _ "$U" & ); until_true 5 test -e "$U/held"; sleep 0.4      # the machine lock, held for 1 s
s=$(perl -MTime::HiRes=time -e 'print int(time * 1000)'); locked true; w=$(( $(perl -MTime::HiRes=time -e 'print int(time * 1000)') - s ))
is "a second holder of the machine lock waits until the first lets go" "$([ "$w" -ge 200 ] && [ "$w" -le 900 ] && echo waited || echo "$w ms")" waited
v=$(for m in '' CLAUDECODE=1 CLAUDE_CODE_SESSION_ID=s1 CLAUDE_CODE_ENTRYPOINT=cli; do
  env -u CLAUDECODE -u CLAUDE_CODE_SESSION_ID -u CLAUDE_CODE_ENTRYPOINT CLAUDE_CONFIG_DIR=/cfg ${m:+"$m"} \
    bash -c '. "$1/lib/platform.sh"; plat_clean_host_env; printf "%s;" "${CLAUDE_CONFIG_DIR-unset}"' _ "$HERE"
done)
is "plat_clean_host_env clears CLAUDE_CONFIG_DIR only when a Claude parent session marker is present" "$v" "/cfg;unset;unset;unset;"

fi; section_end
if section wake; then
echo "a turn's end wakes the runner"
for s in w x; do tmux -L "$SOCK$s" new-session -d "sleep 60"; done      # a server of the runner's, and another beside it
W=$(tmux -L "${SOCK}w" display-message -p '#{socket_path}'); X=$(tmux -L "${SOCK}x" display-message -p '#{socket_path}')
run bash -c '. "$1/lib/tmux.sh"; . "$1/lib/wait.sh"; declare -F nap > /dev/null || exit 3
  declare -A S=([socket]=$2); d=$4; mkdir -p "$d/a" "$d/b" "$d/c"
  ms() { perl -MTime::HiRes=time -e "print int(time * 1000)"; }
  ends() { echo "t=1 event=stop" >> "$d/$1/events"; tmux -S "$2" wait-for -S "$d/$1"; }     # a hook wrote a turn end and signalled
  ends a "$2"; LOOK_N=1; t=$(ms); nap "$d/a" 5; echo "kept $(( $(ms) - t ))"
  LOOK_N=0; ends b "$2"; ends b "$2"; t=$(ms); nap "$d/b" 5; echo "pair $(( $(ms) - t ))"
  ends c "$3"; LOOK_N=1; t=$(ms); nap "$d/c" 1; echo "decoy $(( $(ms) - t ))"' _ "$HERE" "$W" "$X" "$T/nap"
took() { sed -n "s/^$1 //p" <<< "$OUT"; }      # <case> -> the milliseconds its nap took
[ "$(took kept)" -lt 2000 ] 2>/dev/null && ok "a turn's end signalled before the runner waits ends its wait at once" || no "a turn's end signalled before the runner waits ends its wait at once"
[ "$(took pair)" -lt 2000 ] 2>/dev/null && ok "so do two in a row, whose two signals cancel each other" || no "so do two in a row, whose two signals cancel each other"
[ "$(took decoy)" -ge 900 ] 2>/dev/null && [ "$(took decoy)" -lt 3000 ] && ok "a signal on another tmux server does not end it, and a poll does" || no "a signal on another tmux server does not end it, and a poll does"
tmux -S "$W" kill-server; tmux -S "$X" kill-server; rm -f "$W" "$X"
conf poll=30
scenario 'turn() { result status=done turn=$1; end_turn; }'
start 10; expect "with a 30 s poll, a step whose turn ends at once is done within 10 s" 0 "done"
run timeout 10 "$R" continue "$D" --input "$T/input2"; expect "and so is a continue" 0 "done"
conf

fi; section_end
if section start; then
echo "a session starts, and its step is complete"
scenario <<'EOF'
turn() { printf '%s' "${LC_ALL-unset}" > "$DIR/lc_all"; result status=done; end_turn; }
EOF
run env -u LC_ALL "$R" start "$D" --topic "$TOPIC" --role tester --backend fake --model "$SC" --effort low --cwd "$T/cwd" --input "$T/input"
is "a session runs in its caller's locale, not the runner's own" "$(tail -1 <<< "$OUT") $(cat "$D/lc_all")" "done unset"
scenario 'turn() { working 1; beat; result status=done note=hello; end_turn; }'
start; expect "a session that writes its result and ends its turn is done" 0 "done"
is "the outcome names the step and its result" "$(kv "$D/outcome.kv" step) $(kv "$D/outcome.kv" status) $(kv "$D/outcome.kv" result_fp)" "1 done $(git hash-object --no-filters "$D/result.kv")"
is "the input reached the CLI as a file to read" "$(inputs 1)" "Read and execute $D/input.1.md"
told_turn_end "$D/input.1.md" && ok "the input ends with the turn-end constraint" || no "the input ends with the turn-end constraint"
is "nothing of the session is written into its working directory" "$(ls -A "$T/cwd")" ""
is "its window is pinned at its size, whoever attaches, and its pane is logged" "$(tmux -L "$SOCK" show-options -w -t "=$(sname):" window-size) $([ -s "$D/pane.log" ] && echo logged)" "window-size manual logged"
run "$R" peek "$D"; expect "peek shows the screen of a session left alive" 0 "> Read and execute"
run "$R" peek "$D" --attach; expect "peek --attach prints a read-only attach command" 0 "attach -r"
run "$R" start "$D" --topic "$TOPIC" --role tester --backend fake --model "$SC" --effort low --cwd "$T/cwd" --input "$T/input"
expect "a directory that holds a session is not started twice" 2 "already holds a session"
# host agent environment isolation and Linux user-systemd cgroup scope detachment
# each case starts a fresh tmux server so the server's own environment and cgroup are exercised
cgroup_of() { awk -F: '$1 == "0" || $2 == "name=systemd" { print $3; exit }' "/proc/$1/cgroup" 2>/dev/null; }
kill_sock() { local p; p=$(kv "$D/session.kv" socket); tmux -L "$1" kill-server 2>/dev/null; [ -z "$p" ] || rm -f "$p"; }
start_env() { run env "$@" "$R" start "$D" --topic "$TOPIC" --role tester --backend fake --model "$SC" --effort low --cwd "$T/cwd" --input "$T/input"; }
conf tmux_socket="${SOCK}a"
scenario <<'EOF'
turn() {
  local v stripped=""
  for v in CLAUDECODE CLAUDE_CODE_ENTRYPOINT CLAUDE_AGENT_SDK_VERSION CLAUDE_CODE_SESSION_ID \
           CLAUDE_CODE_HOST_SESSION_ID CLAUDE_CODE_CHILD_SESSION CLAUDE_CODE_SESSION_ATTENDED \
           CLAUDE_CODE_MESSAGING_SOCKET CLAUDE_CODE_MESSAGING_TOKEN CLAUDE_CODE_EXECPATH \
           CLAUDE_CODE_DESKTOP_APP_VERSION CLAUDE_EFFORT CLAUDE_PID CODEX_INTERNAL_ORIGINATOR_OVERRIDE \
           CLAUDE_CONFIG_DIR; do
    [ -z "${!v:-}" ] || stripped+="$v=${!v};"
  done
  printf 'stripped=%s|proxy=%s,%s,%s,%s|codex=%s|xdg=%s,%s|hp=%s,%s' \
    "$stripped" "${HTTP_PROXY:-}" "${HTTPS_PROXY:-}" "${ALL_PROXY:-}" "${NODE_USE_ENV_PROXY:-}" \
    "${CODEX_HOME:-}" "${XDG_CONFIG_HOME:-}" "${XDG_STATE_HOME:-}" "${HOME:+set}" "${PATH:+set}" > "$DIR/env"
  result status=done; end_turn
}
EOF
start_env CLAUDECODE=1 CLAUDE_CODE_ENTRYPOINT=host-ade CLAUDE_AGENT_SDK_VERSION=0.1 \
  CLAUDE_CODE_SESSION_ID=s1 CLAUDE_CODE_HOST_SESSION_ID=h1 CLAUDE_CODE_CHILD_SESSION=1 \
  CLAUDE_CODE_SESSION_ATTENDED=1 CLAUDE_CODE_MESSAGING_SOCKET=/tmp/m CLAUDE_CODE_MESSAGING_TOKEN=t \
  CLAUDE_CODE_EXECPATH=/bin/cli CLAUDE_CODE_DESKTOP_APP_VERSION=1.0 CLAUDE_EFFORT=high CLAUDE_PID=99 \
  CODEX_INTERNAL_ORIGINATOR_OVERRIDE="host-ade" CLAUDE_CONFIG_DIR="$T/parent-claude" \
  HTTP_PROXY=http://127.0.0.1:8080 HTTPS_PROXY=http://127.0.0.1:8080 ALL_PROXY=socks5://127.0.0.1:1080 \
  NODE_USE_ENV_PROXY=1 CODEX_HOME="$T/user-codex"
is "a nested host session strips parent agent variables and keeps proxy, CODEX_HOME, XDG, HOME and PATH" \
  "$RC $(tail -1 <<< "$OUT") $(cat "$D/env")" \
  "0 done stripped=|proxy=http://127.0.0.1:8080,http://127.0.0.1:8080,socks5://127.0.0.1:1080,1|codex=$T/user-codex|xdg=$XDG_CONFIG_HOME,$XDG_STATE_HOME|hp=set,set"
kill_sock "${SOCK}a"
conf tmux_socket="${SOCK}b"
scenario 'turn() { printf "%s|%s" "${CLAUDE_CONFIG_DIR-unset}" "${CLAUDE_EFFORT-unset}" > "$DIR/env"; result status=done; end_turn; }'
start_env -u CLAUDECODE -u CLAUDE_CODE_ENTRYPOINT -u CLAUDE_CODE_SESSION_ID CLAUDE_CONFIG_DIR="$T/user-claude" CLAUDE_EFFORT=high
is "in a plain shell without Claude session markers, CLAUDE_CONFIG_DIR stays while runtime vars are still cleared" \
  "$RC $(tail -1 <<< "$OUT") $(cat "$D/env")" "0 done $T/user-claude|unset"
kill_sock "${SOCK}b"
# Item 4: reusing an existing dirty tmux server still isolates each new pane by caller intent
conf tmux_socket="${SOCK}f"
env CLAUDECODE=1 CLAUDE_CONFIG_DIR="$T/dirty-claude" CLAUDE_AGENT_SDK_VERSION=0.1 CODEX_INTERNAL_ORIGINATOR_OVERRIDE=host \
  tmux -L "${SOCK}f" new-session -d -s keeper 'sleep 60'
scenario 'turn() { printf "%s|%s|%s|%s" "${CLAUDECODE-unset}" "${CLAUDE_CONFIG_DIR-unset}" "${CLAUDE_AGENT_SDK_VERSION-unset}" "${CODEX_INTERNAL_ORIGINATOR_OVERRIDE-unset}" > "$DIR/env"; result status=done; end_turn; }'
D="$T/reuse-1"; start_env -u CLAUDECODE -u CLAUDE_CODE_ENTRYPOINT -u CLAUDE_CODE_SESSION_ID -u CLAUDE_CONFIG_DIR
is "reusing a dirty tmux server from a clean shell clears all runtime vars and server CLAUDE_CONFIG_DIR" \
  "$RC $(cat "$D/env")" "0 unset|unset|unset|unset"
D="$T/reuse-2"; start_env -u CLAUDECODE -u CLAUDE_CODE_ENTRYPOINT -u CLAUDE_CODE_SESSION_ID CLAUDE_CONFIG_DIR="$T/user's claude"
is "reusing a dirty server from a plain shell with explicit CLAUDE_CONFIG_DIR preserves its exact value" \
  "$RC $(cat "$D/env")" "0 unset|$T/user's claude|unset|unset"
D="$T/reuse-3"; start_env CLAUDECODE=1 CLAUDE_CONFIG_DIR="$T/parent-claude"
is "reusing a dirty server from a nested caller strips CLAUDE_CONFIG_DIR too" \
  "$RC $(cat "$D/env")" "0 unset|unset|unset|unset"
kill_sock "${SOCK}f"
if plat_user_systemd; then
  conf tmux_socket="${SOCK}c"; scenario 'turn() { result status=done; end_turn; }'
  start; spid=$(kv "$D/session.kv" server_pid); cg=$(cgroup_of "$spid"); mine=$(cgroup_of $$)
  is "with Linux user systemd, a new tmux server starts in its own transient .scope" \
    "$RC $([[ $cg == *.scope ]] && echo scope) $([ "$cg" != "$mine" ] && echo detached)" "0 scope detached"
  kill_sock "${SOCK}c"
  conf tmux_socket="${SOCK}d"; scenario 'turn() { result status=done; end_turn; }'
  start_env -u XDG_RUNTIME_DIR; spid=$(kv "$D/session.kv" server_pid)
  is "without XDG_RUNTIME_DIR, starting a tmux server falls back to the caller's cgroup cleanly" \
    "$RC $(tail -1 <<< "$OUT") $([ "$(cgroup_of "$spid")" = "$mine" ] && echo same)" "0 done same"
  kill_sock "${SOCK}d"
  mkdir -p "$T/bad-sd"; printf '#!/bin/sh\nexit 1\n' > "$T/bad-sd/systemd-run"; chmod +x "$T/bad-sd/systemd-run"
  conf tmux_socket="${SOCK}e"; scenario 'turn() { result status=done; end_turn; }'
  start_env PATH="$T/bad-sd:$PATH"; spid=$(kv "$D/session.kv" server_pid)
  is "when systemd-run is refused, starting a tmux server falls back cleanly" \
    "$RC $(tail -1 <<< "$OUT") $([ "$(cgroup_of "$spid")" = "$mine" ] && echo same)" "0 done same"
  kill_sock "${SOCK}e"
else
  ok "(SKIP: user systemd is not available on this host; tmux server scope detachment not asserted)"
fi
conf

fi; section_end
if section process; then
echo "the process ends"
scenario 'turn() { result status=done; quit; }'
start; expect "a CLI that exits at once after writing its result leaves the step done" 0 "done"
scenario 'turn() { working 1; result status=done; quit; }'
start; expect "so does one that exits while the runner waits on it" 0 "done"
scenario 'turn() { quit; }'
start; expect "a CLI that exits with no result fails the step" 1 "failed dead"
is "and the outcome reports the CLI's build beside the one the declaration was measured on, and keeps the screen" \
  "$(kv "$D/outcome.kv" cli) | $(kv "$D/outcome.kv" measured) | $([ -s "$(kv "$D/outcome.kv" screen)" ] && echo kept)" "fake-cli 1.0 | fake-cli 0.9 | kept"
BACKEND=absent; scenario < /dev/null
start; expect "a CLI that is not installed is refused before any session starts, by name" 2 "absent CLI is not installed" "/nonexistent/cli"
is "and leaves no session behind" "$([ -e "$D/session.kv" ] && echo record)$([ -e "$D/pane.log" ] && echo pane)" ""
BACKEND=holey; sed 's|{prompt}|{prompt} {nosuch}|' "$C/backends/fake.kv" > "$C/backends/holey.kv"; scenario < /dev/null
start; expect "so is a launch line with a placeholder the runner does not fill" 2 "placeholder the runner does not fill"
BACKEND=noisy; sed 's|^cmd.version=.*|cmd.version=echo "(node:1) Warning: experimental proxy" >\&2; echo "noisy-cli 2.3.4"|' "$C/backends/fake.kv" > "$C/backends/noisy.kv"
scenario 'turn() { result status=done; quit; }'
start; is "a version command's stderr warning does not pollute session.kv's cli field" "$RC $(tail -1 <<< "$OUT") $(kv "$D/session.kv" cli)" "0 done noisy-cli 2.3.4"
BACKEND=errver; sed 's|^cmd.version=.*|cmd.version=echo "stderr-cli 1.2" >\&2|' "$C/backends/fake.kv" > "$C/backends/errver.kv"
scenario 'turn() { result status=done; quit; }'
start; is "when stdout is empty, cli falls back to stderr's first line" "$RC $(tail -1 <<< "$OUT") $(kv "$D/session.kv" cli)" "0 done stderr-cli 1.2"
unset BACKEND
run env TMPDIR=/nonexistent-dir "$R" ready fake; expect "an unusable TMPDIR refuses readiness rather than merging stderr" 1 "temporary file"
run "$R" ready fake absent nosuch; expect "ready names each backend a session cannot start on, and why" 1 "absent CLI is not installed" "no declaration for backend nosuch"
is "and not one it can" "$(grep -c fake <<< "$OUT")" 0
run "$R" ready fake; is "and says nothing, exit 0, when every one can" "$RC:$OUT" "0:"
sed 's|^cmd.version=.*|cmd.version=echo secret-stderr >\&2; exit 1|' "$C/backends/fake.kv" > "$C/backends/vfail.kv"
sed 's|^cmd.version=.*|cmd.version=exit 124|' "$C/backends/fake.kv" > "$C/backends/vtime.kv"
sed 's|^cmd.version=.*|cmd.version=exit 126|' "$C/backends/fake.kv" > "$C/backends/vexec.kv"
grep -v '^cmd\.version=' "$C/backends/fake.kv" > "$C/backends/nover.kv"
run "$R" ready vfail; is "version exit 1 refuses without leaking stderr" "$RC $(grep -c 'failed (exit 1)' <<< "$OUT") $(grep -c 'secret-stderr' <<< "$OUT")" "1 1 0"
run "$R" ready vtime; expect "version exit 124 refuses as timed out" 1 "timed out (exit 124)"
run "$R" ready vexec; expect "version exit 126 refuses as not executable" 1 "could not be executed (exit 126)"
run "$R" ready nover; is "a declaration with no cmd.version stays accepted silently" "$RC:$OUT" "0:"
run "$R" declares fake sig.working; expect "a caller can ask what a backend declares" 0 "Working"
run "$R" declares fake sig.nothing;   expect "and learns when it declares nothing" 1

fi; section_end
if section continue; then
echo "a step continues in the same session"
conf time_limit=4
scenario 'turn() { case $1 in 2|4) result status=done turn=$1 ;; esac; end_turn; }'
start; expect "a turn's end with no result is reminded, and the result then completes the step" 0 "done"
tick 5
run "$R" continue "$D" --input "$T/input2"; expect "the next step goes to the same session and is done: the time it sat between steps is not its own" 0 "done"
is "its input was typed into the session, and its prompt carries the line's checksum" \
  "$(inputs 3) $(grep -c " event=prompt sum=$(lsum "Read and execute $D/input.2.md")\$" "$D/events")" "Read and execute $D/input.2.md 1"
is "each step had its own reminder, which asks for the result" "$(grep -c '^Write your result file' "$D/fake.inputs") $(inputs 4 | cut -c1-22)" "2 Write your result file"
is "step 1's result and outcome were moved aside, step 2's are the current ones" "$(kv "$D/result.1.kv" turn) $(kv "$D/result.kv" turn) $(kv "$D/outcome.1.kv" step) $(kv "$D/outcome.kv" step)" "2 4 1 2"
told_turn_end "$D/input.2.md" && ok "the continuation's input ends with the turn-end constraint too" || no "the continuation's input ends with the turn-end constraint too"
run "$R" stop "$D"; expect "stop ends the session" 0 "ended"
gone && ok "the session is gone" || no "the session is gone"
run "$R" continue "$D" --input "$T/input2"; expect "a session that is gone is not continued" 2 "fresh session"
conf
scenario 'turn() { case $1 in 1) result status=done from=step1; end_turn; working 2; result status=done from=late; end_turn ;; 2) end_turn ;; 3) result status=done from=step2; end_turn ;; esac; }'
start
run "$R" continue "$D" --input "$T/input2"; expect "a result the last step's tail left behind is not the next step's" 0 "done"
is "the step was reminded and wrote its own" "$(kv "$D/result.kv" from) $(inputs 3 | cut -c1-22)" "step2 Write your result file"

fi; section_end
if section background; then
echo "background work keeps a turn open"
scenario 'turn() { result status=done from=first; end_turn shell; hold_turn; wake; result status=done from=wake; end_turn; }'
bg_start
until_true 10 events_are 1
until_true 10 polled
[ ! -e "$D/outcome.kv" ] && ok "a turn that ends while a background shell runs is not the step's end" || no "a turn that ends while a background shell runs is not the step's end"
: > "$D/go"
until_true 10 finished
is "the step ends at the turn the shell's end wakes, with that turn's result" "$(cat "$D.log") $(kv "$D/result.kv" from) $(kv "$D/outcome.kv" result_fp)" "done wake $(git hash-object --no-filters "$D/result.kv")"

fi; section_end
if section stops; then
echo "a stop the backend shows on screen"
scenario <<'EOF'
turn() { case $1 in 1) say "API Error: 529 Overloaded"; end_turn; for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do printf '\r\033[K'; say "the stream ends"; printf '> '; sleep 0.05; done; printf '\r\033[K' ;; 2) end_turn ;; 3) result status=done; end_turn ;; esac; }
EOF
start; expect "an overload whose screen still moves at the turn's end is handed back once it settles, not reminded" 1 "overloaded"
is "the session is kept and nothing was typed into it" "$(kv "$D/session.kv" state) $(wc -l < "$D/fake.inputs" | tr -d ' ')" "held 1"
run "$R" wait "$D"; expect "taken up again, the session is told to continue, and the words it answered so are no new stop" 0 "done"
is "with the continue text, the runner's own" "$(inputs 2)" "continue"
scenario 'turn() { case $1 in 1) say "quota used up; waiting for it to reset"; working 2; end_turn ;; 2) result status=done; end_turn ;; esac; }'
start; expect "a limit's words a working session printed are its own text: its turn's end with no result" 0 "done"
is "brings a reminder, not a hand-back" "$(inputs 2 | cut -c1-22)" "Write your result file"

fi; section_end
if section quota; then
echo "a quota limit the CLI waits out by itself"
# as a CLI's, its screen settles after its turn's end is reported, so the wait is read with that end
w='say "quota used up; waiting for it to reset"; end_turn; for i in $(seq 16); do printf "\r\033[K"; say "it waits"; printf "> "; sleep 0.05; done; hold_turn'
shut() { "$R" status | grep -c 'closed until'; }      # 1 while the panel shows a backend closed by a quota wait
conf "notify.cmd=$R status | grep -c 'closed until' > $T/shut; $T/notify.sh"      # and what it showed when a notice went out
scenario "turn() { case \$1 in 1) $w; printf '\r\033[K'; result status=done; end_turn ;; 2) end_turn ;; 3) result status=done; end_turn ;; esac; }"
bg_start; until_true 10 grep -q '^info limit.wait' "$T/notified"
is "is followed: the step waits, its backend closed on this machine before its one notice goes out" "$(kv "$D/session.kv" state) $(cat "$T/shut") $(grep -c '^info limit.wait' "$T/notified")" "waiting 1 1"
kill_runner; : > "$D/go"; until_true 10 events_are 2; run timeout 10 "$R" wait "$D"
is "taken up after a kill through its own closure: the CLI went on, the step is done, its wait in waited, the backend open" "$RC $(tail -1 <<< "$OUT") $([ "$(kv "$D/outcome.kv" waited)" -lt 60 ] 2> /dev/null && echo short) $(shut)" "0 done short 0"
run timeout 10 "$R" continue "$D" --input "$T/input2"; expect "the words of a wait that ended are no new wait: a turn's end with no result is reminded" 0 "done"
scenario "turn() { $w; printf '\033[2J\033[H> '; rm \"\$DIR/go\"; hold_turn; }"
bg_start; until_true 10 state_is waiting; : > "$D/go"; until_true 10 finished
is "a followed wait whose words are gone is handed back, and the backend opened" "$(cat "$D.log") $(shut) $(grep -c '^info limit.wait' "$T/notified")" "limit_unknown 0 2"
scenario "turn() { $w; quit; }"
bg_start; until_true 10 state_is waiting; kill_runner; : > "$D/go"; until_true 10 gone
run timeout 10 "$R" wait "$D"; is "a CLI that ends during a wait fails the step at the next look, its backend opened" "$RC $(tail -1 <<< "$OUT") $(shut)" "1 failed dead 0"
scenario "turn() { $w; }"
bg_start; until_true 10 state_is waiting; kill_runner; run "$R" stop "$D"
is "a followed wait that is stopped opens its backend" "$RC $(shut)" "0 0"
scenario 'turn() { case $1 in 1) say "quota used up; waiting for it to reset" ;; 3) result status=done; end_turn ;; *) end_turn ;; esac; }'      # the wait shown at its prompt
bg_start; until_true 10 state_is waiting; tick 90001; until_true 10 finished; run timeout 10 "$R" wait "$D"
is "a wait handed back past its bound, its words still on screen, is taken up: continue is typed and the step is not followed again" "$(cat "$D.log") $RC $(tail -1 <<< "$OUT") $(inputs 2)" "limit_unknown 0 done continue"

fi; section_end
if section person; then
echo "somebody is at the session"
scenario 'turn() { case $1 in 2) say "answering the person"; end_turn ;; 3) working 2; result status=done; end_turn ;; esac; }'
bg_start; until_true 10 test -s "$D/fake.inputs"; sleep 0.5
if attach; then
  typed "a person typing"; printf '{}' | bash "$HERE/hooks/event.sh" "$D" stop
  until_true 15 finished; is "text in the input line with a person attached hands the step back" "$(cat "$D.log") $(kv "$D/session.kv" state)" "operator held"
  tmux -L "$SOCK" send-keys -t "=$(sname):" Enter      # the person sends their line, the CLI answers it, they leave
  until_true 10 events_are 2
  tmux -L "$SOCK" detach-client -s "=$(sname)" 2>/dev/null
  run "$R" wait "$D"; expect "taken up again, the line it owed is typed and the session is given its turn to answer" 0 "done"
  [[ "$(inputs 3)" == "Write your result file"* ]] && ok "the owed line was the reminder" || no "the owed line was the reminder"
fi
scenario 'turn() { case $1 in 2) result status=done; end_turn ;; esac; }'
bg_start; until_true 10 test -s "$D/fake.inputs"; sleep 0.5
if attach -r; then
  printf '{}' | bash "$HERE/hooks/event.sh" "$D" stop; until_true 15 finished
  is "someone looking does not stop the typing: the owed reminder is typed, and answered" "$(cat "$D.log") $(inputs 2 | cut -c1-22)" "done Write your result file"
fi
scenario 'turn() { case $1 in 2) result status=done; end_turn ;; esac; }'
bg_start; until_true 10 test -s "$D/fake.inputs"; sleep 0.5
if attach; then
  printf '{}' | bash "$HERE/hooks/event.sh" "$D" stop; until_true 15 finished
  is "nor does a client that can type and types nothing: the reminder is typed, and its Enter pressed" "$(cat "$D.log") $(inputs 2 | cut -c1-22)" "done Write your result file"
fi
scenario 'turn() { :; }'
bg_start; until_true 10 test -s "$D/fake.inputs"; sleep 0.5
if attach -r; then
  typed "left by nobody"; printf '{}' | bash "$HERE/hooks/event.sh" "$D" stop
  until_true 10 grep -q '^pending=Write your result file' "$D/session.kv"; tick 7; until_true 15 finished
  is "a client that only looks is not a person typing: nothing is typed over its text, and the quiet session meets the idle limit" \
    "$(cat "$D.log") $(wc -l < "$D/fake.inputs" | tr -d ' ')" "failed idle 1"
  gone && ok "a failed step's session is ended" || no "a failed step's session is ended"
fi

fi; section_end
if section dialogs; then
echo "before the hooks load"
scenario <<'EOF'
startup() { dialog "Do you trust this folder?"; }
turn() { result status=done; end_turn; }
EOF
start; expect "a declared dialog drawn before the CLI's first hook is answered and the step goes on" 0 "done"
is "with one answer" "$(kv "$D/session.kv" dialogs)" 1
scenario <<'EOF'
startup() { until [ -e "$DIR/go" ]; do sleep 0.1; done; dialog "Do you trust this folder?"; }
turn() { result status=done; end_turn; }
EOF
bg_start; until_true 10 test -e "$D/pane.log"
if attach -r; then
  : > "$D/go"; until_true 15 finished
  is "someone looking does not stop a dialog's answer" "$(cat "$D.log") $(kv "$D/session.kv" dialogs)" "done 1"
fi
scenario <<'EOF'
startup() { printf '> Allow this folder? (y/N) '; IFS= read -r _; }
turn() { result status=done; end_turn; }
EOF
start; expect "a start-up prompt no declaration knows, holding the CLI before its hooks, fails the step at its start" 1 "failed start"

fi; section_end
if section adopt; then
echo "a session whose runner was killed is taken up"
scenario 'turn() { working 3; result status=done; end_turn; }'
bg_start; until_true 10 test -e "$D/pane.log"; kill_runner
grep -vE '^(pane_pid|pane_start|server_pid|server_start|socket)=' "$D/session.kv" > "$T/f" && cat "$T/f" > "$D/session.kv"   # killed before it wrote down what it started
run "$R" wait "$D"; expect "a session started but not written down is found by its name and the directory it holds, and waited on" 0 "done"
# killed sooner still: the session exists and nothing else was done for it
scenario 'turn() { working 2; result status=done; end_turn; }'
mkdir -p "$D"; cp "$T/input" "$D/input.1.md"; NAME="topic-x-$(basename "$D")"
printf 'name=%s\ntopic=%s\nrole=tester\nbackend=fake\nmodel=%s\ndecl=%s\nstep=1\nstate=running\nev_seen=0\nsock=%s\nstarted_t=%s\nstep_t=%s\n' \
  "$NAME" "$TOPIC" "$SC" "$C/backends/fake.kv" "$SOCK" "$(date +%s)" "$(date +%s)" > "$D/session.kv"
tmux -L "$SOCK" new-session -d -s "$NAME" -x 220 -y 50 "bash $HERE/self-check/fake-cli.sh $HERE $D $SC start" \; set-option -t "=$NAME:" @wf_dir "$D"
run "$R" wait "$D"; expect "a session that exists and has nothing else yet is taken up as well" 0 "done"
is "with its window pinned and its pane logged, as a start would have left it" "$(tmux -L "$SOCK" show-options -w -t "=$NAME:" window-size) $([ -s "$D/pane.log" ] && echo logged)" "window-size manual logged"
scenario 'turn() { working 30; }'
bg_start; until_true 10 test -e "$D/pane.log"; kill_runner
grep -vE '^(pane_pid|pane_start|server_pid|server_start|socket)=' "$D/session.kv" > "$T/f" && cat "$T/f" > "$D/session.kv"
run "$R" stop "$D"; expect "and can be stopped" 0 "ended"
gone && ok "the session is gone" || no "the session is gone"

fi; section_end
if section typing; then
echo "a runner killed while it typed a line"
scenario 'turn() { result status=done turn=$1; end_turn; }'
start
real_tmux=$(command -v tmux)
printf '#!/bin/sh\n"%s" "$@" || exit $?\ncase " $* " in *" send-keys "*) [ -z "${KILL_AFTER_LINE:-}" ] || kill -KILL "$PPID" ;; esac\n' "$real_tmux" > "$T/bin/tmux"; chmod +x "$T/bin/tmux"
run env KILL_AFTER_LINE=1 PATH="$T/bin:$PATH" "$R" continue "$D" --input "$T/input2"
is "the runner is killed once the line is typed, before its Enter" "$RC $(wc -l < "$D/fake.inputs" | tr -d ' ')" "137 1"
rm "$T/bin/tmux"
run "$R" wait "$D"; expect "taken up, the line stands in the input line: its Enter is pressed, and its turn runs" 0 "done"
is "and it is not typed again" "$(kv "$D/result.kv" turn) $(wc -l < "$D/fake.inputs" | tr -d ' ')" "2 2"
# killed before it typed: the typing mark is written down, the line never left
scenario 'turn() { result status=done turn=$1; end_turn; }'
start; mv "$D/result.kv" "$D/result.1.kv"; mv "$D/outcome.kv" "$D/outcome.1.kv"; cp "$T/input2" "$D/input.2.md"
{ grep -vE '^(step|state|pending|pending_kind|typing)=' "$D/session.kv"
  printf 'step=2\nstate=running\npending=Read and execute %s/input.2.md\npending_kind=input\ntyping=2\n' "$D"; } > "$T/f" && cat "$T/f" > "$D/session.kv"
run "$R" wait "$D"; expect "killed before it typed: the process that takes the step up types the line" 0 "done"
is "once" "$(kv "$D/result.kv" turn) $(wc -l < "$D/fake.inputs" | tr -d ' ') $(inputs 2)" "2 2 Read and execute $D/input.2.md"
scenario 'turn() { result status=done turn=$1; end_turn; }'
start; mv "$D/result.kv" "$D/result.1.kv"; mv "$D/outcome.kv" "$D/outcome.1.kv"      # a continue killed after its two moves
run "$R" continue "$D" --input "$T/input2"; expect "a continue cut short after moving the last result aside can be run again" 0 "done"
is "and the step is the next one" "$(kv "$D/outcome.kv" step) $(kv "$D/result.kv" turn)" "2 2"

fi; section_end
if section stop; then
echo "stopping a session, and a second runner"
conf parallel.fake=1   # one slot, for a start to wait in line for
scenario 'turn() { working 4; result status=done; end_turn; }'
bg_start; A=$D; until_true 10 test -e "$A/pane.log"
run "$R" wait "$A"; expect "a second runner process is not let onto a session one is waiting on" 2 "another runner process"
scenario 'turn() { : > "$DIR/i-ran"; result status=done; end_turn; }'
bg_start; B=$D; until_true 10 grep -q "waiting for one of the 1 session slot" "$B.log"; kill_runner      # killed while it waited in line
is "a start killed while it waited in line left a record and no session" "$(kv "$B/session.kv" state) $([ -e "$B/pane.log" ] && echo started || echo never)" "starting never"
run "$R" wait "$B"; expect "taking it up says so as an outcome" 1 "failed dead"
is "which the caller can read" "$(kv "$B/outcome.kv" status) $(kv "$B/outcome.kv" reason)" "failed dead"
scenario 'turn() { : > "$DIR/i-ran"; result status=done; end_turn; }'
bg_start; B=$D; until_true 10 grep -q "waiting for one of the 1 session slot" "$B.log"
run "$R" stop "$B"; expect "a session stopped while its start waits in line" 0 "ended"
D=$A; until_true 15 finished; D=$B; until_true 10 finished
is "is not started when the slot frees" "$(tail -1 "$B.log") $([ -e "$B/i-ran" ] && echo ran || echo never)" "failed dead never"
conf
scenario 'turn() { working 30; }'
bg_start; until_true 10 test -e "$D/pane.log"
run "$R" stop "$D"; until_true 10 finished
is "a running step stopped: its runner reports it failed dead and gives its slot back" "$(tail -1 "$D.log") $(ls "$STATE/slots/fake" | wc -l | tr -d ' ')" "failed dead 0"
# B9: a failed step whose live pane cannot be killed refuses before releasing its slot
conf parallel.fake=1
scenario 'turn() { end_turn; }'
real_tmux=$(command -v tmux)
printf '#!/bin/sh\ncase " $* " in *" kill-session "*) exit 1 ;; esac\nexec "%s" "$@"\n' "$real_tmux" > "$T/bin/tmux"; chmod +x "$T/bin/tmux"
D="$T/ses-b9"; run env PATH="$T/bin:$PATH" "$R" start "$D" --topic "$TOPIC" --role tester --backend fake --model "$SC" --effort high --cwd "$T" --input "$T/input"
rm "$T/bin/tmux"
is "a failed step whose live pane cannot be ended refuses without outcome or freeing its slot" \
  "$RC $([ -e "$D/outcome.kv" ] && echo out || echo none) $(ls "$STATE/slots/fake" | wc -l | tr -d ' ')" "2 none 1"
run "$R" stop "$D"; expect "ending it directly cleans up the pane and slot" 0 "ended"
conf
conf tmux_socket="${SOCK}b"
scenario 'turn() { working 30; }'
bg_start; until_true 10 test -e "$D/pane.log"; kill_runner
P2=$(tmux -L "${SOCK}b" display-message -p '#{socket_path}'); tmux -L "${SOCK}b" kill-server; rm -f "$P2"       # the machine rebooted
run "$R" stop "$D"; expect "a session that is provably dead is stopped although its socket is gone" 0 "ended"
run "$R" status; is "and its slot is not counted as running" "$(running_on fake)" "0 of 3"
conf

fi; section_end
if section names; then
echo "names, tmux servers, and what a caller may pass"
scenario 'turn() { result status=done; end_turn; }'
start; A=$D; O="$T/other/topic-x/$(basename "$A")"; mkdir -p "$O"
run "$R" start "$O" --topic "$T/other/topic-x" --role tester --backend fake --model "$SC" --effort low --cwd "$T/cwd" --input "$T/input"
is "two topics of one name run at once in different directories, under names of their own" "$RC $(tmux -L "$SOCK" list-sessions -F '#{@wf_dir}' | grep -cxF -e "$A" -e "$O")" "0 2"
# a start killed before it ran left a record with no pane, under the name the
# other directory's session has, as two paths with one checksum would
mkdir -p "$T/stale"; printf 'name=%s\nstate=starting\nbackend=fake\nsock=%s\nstep=1\nwaiter_pid=999999\nwaiter_start=1\n' "$(kv "$O/session.kv" name)" "$SOCK" > "$T/stale/session.kv"
run "$R" stop "$T/stale"; expect "stopping the record that never ran" 0 "ended"
tmux -L "$SOCK" has-session -t "=$(kv "$O/session.kv" name)" && ok "does not end the other directory's session" || no "does not end the other directory's session"
run "$R" stop "$A"; run "$R" stop "$O"
scenario 'turn() { working 1; quit; }'
start; expect "a session that dies under the runner fails its step" 1 "failed dead"
# the same name for two directories, from a copy of the runner that gives
# every session one name
CP="$T/one-name"; cp -R "$HERE" "$CP"; sed 's/^  name=.*/  name=shared/' "$HERE/run.sh" > "$CP/run.sh"
scenario 'turn() { working 30; }'
R="$CP/run.sh" bg_start; B=$D; until_true 10 grep -q '^pane_pid=' "$B/session.kv"
kill_runner; tmux -L "$SOCK" kill-session -t =shared      # its runner killed, then its pane: its record still says running
scenario 'turn() { working 30; }'
R="$CP/run.sh" bg_start; A=$D; until_true 10 grep -q '^pane_pid=' "$A/session.kv"
run "$R" wait "$B"; is "a step whose pane died fails dead, and the live session that has its name since is not ended" \
  "$(tail -1 <<< "$OUT") $(kv "$A/session.kv" name) $(tmux -L "$SOCK" display-message -p -t =shared: '#{@wf_dir}')" "failed dead shared $A"
run "$R" peek "$B"; v="$RC $(grep -cF "$A" <<< "$OUT")"; run "$R" peek "$B" --attach
is "nor is it shown for that step's record, by peek or peek --attach, nor kept as its screen" "$v $RC $(grep -c shared <<< "$OUT") $(grep -cF "$A" "$(kv "$B/outcome.kv" screen)")" "2 0 2 0 0"
{ grep -vE '^(pane|server)_(pid|start)=' "$B/session.kv"; grep -E '^(pane|server)_(pid|start)=' "$A/session.kv"; } > "$T/f" && cat "$T/f" > "$B/session.kv"   # the record takes that pane for its own
run "$R" stop "$B"; is "nor ended by stop on that record when it takes the session's pane for its own, which says why" "$RC $(tmux -L "$SOCK" display-message -p -t =shared: '#{@wf_dir}') $(grep -c 'left as it is' <<< "$OUT")" "2 $A 1"
run "$R" stop "$A"; until_true 10 finished
# a session stays on the tmux server it was started on when the setting names another
scenario 'turn() { working 30; }'
bg_start; A=$D; until_true 10 grep -q '^pane_pid=' "$A/session.kv"
conf tmux_socket="${SOCK}t"
scenario 'turn() { working 30; }'
bg_start; until_true 10 grep -q '^pane_pid=' "$D/session.kv"; tmux -L "${SOCK}t" new-session -d -s elder "sleep 60"      # one that holds no directory
attaches() { printf "            tmux -S %s attach -r -t '=%s'" "$(kv "$1/session.kv" socket)" "$(kv "$1/session.kv" name)"; }   # <dir>: its line in the panel
run "$R" status; is "status lists the sessions of every tmux server the runner used, each attached on its own, and names one that holds no directory" \
  "$(grep -cxF -e "$(attaches "$A")" -e "$(attaches "$D")" <<< "$OUT") $(grep -c '^  elder ' <<< "$OUT")" "2 1"
run env TMUX_TMPDIR="$T/elsewhere" "$R" status; is "and to a caller under another TMUX_TMPDIR, by the paths of their sockets" "$(grep -cxF -e "$(attaches "$A")" -e "$(attaches "$D")" <<< "$OUT")" 2
rm "$STATE/servers"; run "$R" status; is "and, its list of servers lost, still the sessions of the configured one, an older runner's too" "$(grep -cxF "$(attaches "$D")" <<< "$OUT") $(grep -c '^  elder ' <<< "$OUT")" "1 1"
L="$T/legacy"; mkdir -p "$L"; printf 'name=elder\nsock=%s\nsocket=%s\nstate=starting\nbackend=fake\nstep=1\ndecl=%s\n' "${SOCK}t" "$(tmux -L "${SOCK}t" display-message -p '#{socket_path}')" "$C/backends/fake.kv" > "$L/session.kv"   # an older runner's record of it
run "$R" wait "$L"; is "a record naming a session that holds no directory does not take it up: the step fails, the session lives" "$(tail -1 <<< "$OUT") $(tmux -L "${SOCK}t" has-session -t =elder 2> /dev/null && echo alive)" "failed dead alive"
run "$R" stop "$L"; is "nor does stop end it" "$RC $(tmux -L "${SOCK}t" has-session -t =elder 2> /dev/null && echo alive)" "0 alive"
run "$R" stop "$A"; run "$R" stop "$D"; until_true 10 finished; D=$A; until_true 10 finished
P2=$(tmux -L "${SOCK}t" display-message -p '#{socket_path}'); tmux -L "${SOCK}t" kill-server; rm -f "$P2"; conf
: > "$STATE/servers"; chmod 444 "$STATE/servers"; scenario 'turn() { result status=done; end_turn; }'; start
is "a start whose tmux server cannot be recorded ends its session, frees its slot and names the file" "$RC $(gone && echo gone) $(grep -lx "dir=$D" "$STATE"/slots/fake/* 2> /dev/null | wc -l | tr -d ' ') $(grep -c "^run: start: .*$STATE/servers" <<< "$OUT")" "2 gone 0 1"
run timeout 20 "$R" start "$T/x" --topic "$TOPIC" --role tester --backend fake --model "$SC" --effort low --cwd "$T/cwd" --input "$T/input" --notify
expect "an option with no value is a usage error, not a loop" 2 "needs a value"
run timeout 20 "$R" continue "$D" --input; expect "for continue too" 2 "needs a value"
cp -R "$HERE" "$T/my runner"
run bash "$T/my runner/run.sh" start "$T/y" --topic "$TOPIC" --role tester --backend fake --model "$SC" --effort low --cwd "$T/cwd" --input "$T/input"
expect "a runner under a path the shell would split is refused before any session starts" 2 "may hold only"

fi; section_end
if section concurrent; then
echo "sessions at once"
conf parallel.fake=1   # one slot, for a session to wait in line for
scenario 'turn() { working 3; result status=done; end_turn; }'
bg_start; A=$D; until_true 10 test -e "$A/pane.log"
scenario 'turn() { result status=done; end_turn; }'
bg_start
B=$D
until_true 10 grep -q "waiting for one of the 1 session slot" "$B.log"
grep -q "waiting for one of the 1 session slot" "$B.log" && [ ! -e "$B/pane.log" ] && ok "a second session waits in line for the one slot" || no "a second session waits in line for the one slot"
D=$B; until_true 15 finished
[ "$(kv "$B/session.kv" started_t)" -ge "$(kv "$A/outcome.kv" t)" ] && ok "and starts when the first step is over" || no "and starts when the first step is over"
scenario 'turn() { : > "$DIR/pulse"; say "Working..."; hold_turn; result status=done; end_turn; }'
bg_start; W=$D; until_true 10 grep -q '^quiet_t=' "$W/session.kv"      # its runner has read its limits
conf parallel.fake=1 time_limit=4
( "$R" continue "$B" --input "$T/input2" > "$B.cont.log" 2>&1; echo $? > "$B.cont.rc" ) &
until_true 10 grep -q "waiting for one of the 1 session slot" "$B.cont.log"
grep -q "waiting for one of the 1 session slot" "$B.cont.log" && [ "$(wc -l < "$B/fake.inputs")" -eq 1 ] && ok "a continued step takes a slot like a new one" || no "a continued step takes a slot like a new one"
tick 5; : > "$W/go"
D=$W; until_true 15 finished; until_true 10 test -e "$B.cont.rc"
is "queue time is not the continued step's, and both steps finish" "$(cat "$D.rc") $(tail -1 "$D.log") $(cat "$B.cont.rc") $(tail -1 "$B.cont.log")" "0 done 0 done"
conf parallel.fake=2
scenario 'turn() { working 2; result status=done; end_turn; }'
bg_start; A=$D
scenario 'turn() { working 2; result status=done; end_turn; }'
bg_start; until_true 10 test -e "$D/pane.log" && until_true 10 test -e "$A/pane.log"
run "$R" status; is "with two slots two sessions run at once, and status shows them" "$(running_on fake)" "2 of 2"
is "each with the command that attaches to it, read-only" "$(grep -c -e "attach -r -t '=$(kv "$A/session.kv" name)'" -e "attach -r -t '=$(sname)'" <<< "$OUT")" 2
fits "$OUT" && ok "the panel keeps to 74 columns but for those commands" || no "the panel keeps to 74 columns but for those commands"
[[ $OUT != *$'\033'* ]] && ok "and has no colour when it is piped" || no "and has no colour when it is piped"
until_true 15 finished
conf

# Both waiters load the same pending step before either can claim it. A copy
# supplies the barrier; the production runner is otherwise unchanged.
scenario 'turn() { result status=done turn=$1; end_turn; }'
start
mv "$D/result.kv" "$D/result.1.kv"; mv "$D/outcome.kv" "$D/outcome.1.kv"; cp "$T/input2" "$D/input.2.md"
{ grep -vE '^(step|state|pending|pending_kind|typing|waiter_pid|waiter_start|quiet_t)=' "$D/session.kv"
  printf 'step=2\nstate=running\npending=Read and execute %s/input.2.md\npending_kind=input\n' "$D"; } > "$T/f" && cat "$T/f" > "$D/session.kv"
RACE="$T/race-runner"; cp -R "$HERE" "$RACE"
awk 'index($0, "  case ${S[state]} in") && !done {
  print "  if [ -n \"${WAIT_BARRIER:-}\" ]; then"
  print "    : > \"$WAIT_BARRIER/$$\""
  print "    while [ $(ls -1 \"$WAIT_BARRIER\" | wc -l) -lt 2 ]; do sleep 0.05; done"
  print "  fi"; done=1 } { print } END { exit !done }' "$HERE/run.sh" > "$RACE/run.sh" || exit 2
barrier="$T/wait-barrier"; mkdir "$barrier"
( WAIT_BARRIER="$barrier" timeout 20 "$RACE/run.sh" wait "$D" > "$D.wait1.log" 2>&1; echo $? > "$D.wait1.rc" ) &
( WAIT_BARRIER="$barrier" timeout 20 "$RACE/run.sh" wait "$D" > "$D.wait2.log" 2>&1; echo $? > "$D.wait2.rc" ) &
until_true 25 test -e "$D.wait1.rc" && until_true 5 test -e "$D.wait2.rc"
rc1=$(cat "$D.wait1.rc"); rc2=$(cat "$D.wait2.rc"); n=$(wc -l < "$D/fake.inputs" | tr -d ' ')
case "$rc1:$rc2:$n" in 0:2:2|2:0:2) ok "two waiters loading one step together send it once" ;; *) OUT="rc=$rc1,$rc2; input lines=$n"; no "two waiters loading one step together send it once" ;; esac
run "$R" stop "$D"; expect "the claimed session can be stopped" 0
conf

fi; section_end
if section notice; then
echo "a notice"
rm -f "$T/notified" "$T/notified2"
run "$R" notify page brief.ready "a brief waits"
is "through the machine's command, at the level asked" "$(cat "$T/notified" 2>/dev/null)" "page brief.ready a brief waits"
run "$R" notify info converged "the plan converged" --notify "$T/notify2.sh"
is "and only that one" "$(cat "$T/notified2" 2>/dev/null) $(wc -l < "$T/notified" | tr -d ' ')" "info converged 1"
run "$R" notify info x y --notify "$T/nowhere.sh"; expect "a notice nothing took says so" 1 "no notification command took"
run "$R" notify loud x y; expect "a level that is neither page nor info is refused" 2 "page or info"
mkdir -p "$T/curlbin"; printf '#!/bin/sh\nprintf "%%s\\n" "$@" > "%s/curl.args"; printf 200\n' "$T" > "$T/curlbin/curl"; chmod +x "$T/curlbin/curl"
printf 'https://bark.example/key/\n' > "$C/bark.url"
run env PATH="$T/curlbin:$PATH" "$R" notify page park.blocked "s1 needs a ruling" --notify bark
expect "bark, the notifier the runner ships, is found by its name" 0 "sent"
is "and posts the event, the message and the level to the push URL" "$(grep -c -x -e 'https://bark.example/key' -e 'title=workflows · park.blocked' -e 'body=s1 needs a ruling' -e 'level=timeSensitive' "$T/curl.args")" 4
rm "$C/bark.url"
run "$R" notify info x y --notify bark; expect "without a push URL it says why nothing was sent" 1 "no push URL in $C/bark.url"

fi; section_end
if section declarations; then
echo "the declarations the runner ships"
for d in "$HERE"/backends/*.kv; do
  [ -e "$d" ] || continue
  b=$(basename "$d" .kv); miss=""
  for key in cmd.launch hooks sig.input_line sig.input_empty sig.working; do
    grep -q "^$key=" "$d" || miss="$miss $key"
  done
  is "$b declares every key a session needs" "$miss" ""
  bad=""
  while IFS= read -r key; do
    v=$(bash -c '. "$1/lib/tmux.sh"; decl_get "$2" "$3"' _ "$HERE" "$d" "$key")
    printf '' | grep -E -- "$v" > /dev/null 2>&1; [ $? -le 1 ] || bad="$bad $key"
  done < <(sed -n 's/^\(sig\.[A-Za-z0-9_.]*\)=.*/\1/p' "$d")
  is "every screen text of $b is a valid pattern" "$bad" ""
  h="$HERE/backends/$(sed -n 's/^hooks=//p' "$d")"
  case $b in claude) want="PreCompact:compact PreToolUse(*):tool Stop:stop StopFailure:stopfail UserPromptSubmit:prompt" ;; codex) want="Interrupt:interrupt PreToolUse(*):tool Stop:stop UserPromptSubmit:prompt" ;; *) want="(no events listed for $b here)" ;; esac
  is "the hook template of $b is JSON that runs event.sh with each event's kind and matcher" "$(perl -MJSON::PP -e 'local $/; my $h = decode_json(<STDIN>)->{hooks}; print join " ", map { my $e = $_; map { my $m = defined $_->{matcher} ? "($_->{matcher})" : ""; map { $_->{command} =~ m{^\{RUNNER\}/hooks/event\.sh \{SESSION\} (\w+)} ? "$e$m:$1" : "$e$m:?" } @{ $_->{hooks} } } @{ $h->{$e} } } sort keys %$h' < "$h" 2>&1)" "$want"
done

fi; section_end
if section stand-in; then
echo "the stand-in for run.sh a stage's self-check uses, where run.sh would judge otherwise"
F="$T/stand-in/runner"; mkdir -p "$T/stand-in"; cp -R "$HERE" "$F"; mv "$F/run.sh" "$F/run.real.sh"; cp "$HERE/self-check/fake-run.sh" "$F/run.sh"
fake() { run bash "$F/run.sh" "$1" "$D" ${2:+--role tester --backend fake --model "$SC" --cwd "$T/cwd" --input "$T/input"}; }
scenario 'turn() { result status=done verdict=conforms garbage; end_turn; }'
fake start args; expect "a result with a line that is no key=value is no result" 1 "failed no_result"
scenario 'turn() { result status=done; chmod a-w "$DIR"; end_turn; }'
fake start args; is "a record it cannot write ends the command with 2 and no outcome" "$RC $(grep -c '^done' <<< "$OUT")" "2 0"; chmod u+w "$D"
scenario < /dev/null; mv "$F/turn-end.md" "$F/turn-end.away"; fake start args
is "nor does an input it cannot complete, before any turn" "$RC $(ls "$D" 2> /dev/null | grep -c '^entered')" "2 0"; mv "$F/turn-end.away" "$F/turn-end.md"
scenario < /dev/null; mkdir -p "$D"; sleep 0 & p=$!; wait "$p"
printf 'state=waiting\nstep=1\nturns=1\nrole=tester\nbackend=fake\nmodel=%s\ncwd=%s\nplayer=%s\n' "$SC" "$T/cwd" "$p" > "$D/session.kv"
fake wait; expect "a step waiting out a quota whose player is gone is taken up and fails" 1 "failed dead"
scenario 'turn() { sleep 30; result status=done; end_turn; }'
( bash "$F/run.sh" start "$D" --role tester --backend fake --model "$SC" --cwd "$T/cwd" --input "$T/input" > /dev/null 2>&1 & ); until_true 10 state_is running
p=$(kv "$D/session.kv" player); fake stop; is "stop ends the player with the session, so nothing of it lands after" "$RC $(kill -0 "$p" 2> /dev/null && echo alive) $(kv "$D/session.kv" state)" "0  ended"

fi; section_end
echo "summary: $PASS passed, $FAIL failed"
section_ended && [ "$FAIL" -eq 0 ]
