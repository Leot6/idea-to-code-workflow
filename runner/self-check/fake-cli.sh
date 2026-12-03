#!/usr/bin/env bash
# fake-cli.sh <runner root> <session dir> <scenario file> <first line>
# Stands in for an interactive agent CLI in the runner's self-check: it shows
# an input line "> ", reads the lines typed into it, and for each one runs the
# scenario's `turn <n> <line>` function. The first line arrives as an
# argument, the way a real CLI takes its opening message. Every line received
# is logged to <session dir>/fake.inputs and, as a real CLI does, given to the
# prompt hook as the payload's prompt. A scenario uses these:
#   say <text>            print a line of transcript
#   working <seconds>     show the working text for that long, as a real CLI
#                         does: above an empty input line, gone when the work is
#   beat                  a tool call: run the tool hook
#   result <key=value>... write result.kv
#   end_turn [shell]      the turn ends: run the stop hook, with nothing
#                         running, or with one background shell running
#   wake                  a background task ended and woke the session: run
#                         the prompt hook for a line nobody typed
#   dialog <text>         show a dialog and wait for Enter
#   quit                  the CLI exits, and the pane with it
# A scenario's `startup` function is a start-up dialog, shown before any hook
# runs.
RUNNER=$1; DIR=$2; SCENARIO=$3; first=$4
# the self-check's own commands (its movable clock) come first, as they do for the runner
[ -z "${FAKE_CLI_PATH:-}" ] || PATH="$FAKE_CLI_PATH:$PATH"
say() { printf '%s\n' "$*"; }
working() { printf 'Working...\n> '; sleep "$1"; printf '\r\033[K\033[1A\r\033[K'; }
# Keep an intermediate result or partial event observable until the test releases it.
hold_turn() {
  while [ ! -e "$DIR/go" ]; do
    [ ! -e "$DIR/pulse" ] || beat
    sleep 0.1
  done
}
hook() { bash "$RUNNER/hooks/event.sh" "$DIR" "$@"; }    # <kind>, its payload on stdin
prompt() { perl -MJSON::PP -e 'print JSON::PP->new->encode({ hook_event_name => "UserPromptSubmit", prompt => $ARGV[0] })' "$1" | hook prompt; }
beat() { hook tool; }
result() { printf '%s\n' "$@" > "$DIR/result.kv"; }
end_turn() {
  local tasks='{"type":"subagent","status":"done","id":"old"}'
  [ "${1:-}" != shell ] || tasks+=',{"type":"shell","status":"running","id":"sh"}'
  printf '{"hook_event_name":"Stop","background_tasks":[%s]}' "$tasks" | hook stop
}
wake() { prompt "<task-notification>a background task ended</task-notification>"; }
dialog() { say "$1"; IFS= read -r -s _; }
quit() { exit 0; }
turn() { :; }
. "$SCENARIO"
! declare -F startup > /dev/null || startup
n=1; line=$first
say "> $line"
while :; do
  printf '%s\n' "$line" >> "$DIR/fake.inputs"
  prompt "$line"
  turn "$n" "$line"
  n=$((n + 1))
  printf '> '
  IFS= read -r line || exit 0
done
