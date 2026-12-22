#!/usr/bin/env bash
# run.sh — start, continue, wait on and end agent sessions. README.md's
# "Commands" gives every command, what it does and how it exits; run with no
# command, it prints their usage.
set -uo pipefail
CALLER_LC_ALL=${LC_ALL-}; CALLER_LC_ALL_SET=${LC_ALL+1}; CALLER_PATH=$PATH
export LC_ALL=C
PROG=run
RUNNER_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
die() { echo "$PROG: $*" >&2; exit 2; }
[ "${BASH_VERSINFO[0]}" -gt 4 ] || { [ "${BASH_VERSINFO[0]}" -eq 4 ] && [ "${BASH_VERSINFO[1]}" -ge 4 ]; } \
  || die "needs bash 4.4 or later; this is $BASH_VERSION"
. "$RUNNER_ROOT/lib/tmux.sh"
. "$RUNNER_ROOT/lib/machine.sh"
. "$RUNNER_ROOT/lib/wait.sh"

# The session record: session.kv in the session's directory, the runner's own.
declare -A S=()
DECL=""
ses_load() { # <dir>
  local line
  S=()
  [ -f "$1/session.kv" ] || return 1
  while IFS= read -r line; do [[ $line == *=* ]] && S[${line%%=*}]=${line#*=}; done < "$1/session.kv"
  DECL=${S[decl]:-}
}
ses_save() { # <dir>
  local k
  for k in "${!S[@]}"; do printf '%s=%s\n' "$k" "${S[$k]}"; done | LC_ALL=C sort > "$1/session.kv.tmp.$$" \
    && mv "$1/session.kv.tmp.$$" "$1/session.kv" || die "cannot write $1/session.kv"
}
alive() { ses_alive "${S[pane_pid]:-}" "${S[pane_start]:-x}" "${S[server_pid]:-}" "${S[server_start]:-x}"; }

# adopt: a record that names no pane (the runner was killed between starting
# the session and writing down what it started) is completed from tmux, by the
# session's name, when that session holds this directory. rc 1 when there is
# no such session. What the start may not have got to (the window's size, the
# pane's log) is done again.
adopt() { # <dir>
  local t
  [ -z "${S[pane_pid]:-}" ] || return 0
  t=(tmux -L "${S[sock]:-$(cfg tmux_socket)}")
  [ "$("${t[@]}" display-message -p -t "=${S[name]}:" '#{@wf_dir}' 2>/dev/null)" = "$1" ] || return 1
  S[socket]=$("${t[@]}" display-message -p -t "=${S[name]}:" '#{socket_path}')
  S[pane_pid]=$("${t[@]}" display-message -p -t "=${S[name]}:" '#{pane_pid}')
  S[server_pid]=$("${t[@]}" display-message -p -t "=${S[name]}:" '#{pid}')
  S[pane_start]=$(plat_starttime "${S[pane_pid]}" || echo 0); S[server_start]=$(plat_starttime "${S[server_pid]}" || echo 0)
  "${t[@]}" set-option -w -t "=${S[name]}:" window-size manual 2>/dev/null
  "${t[@]}" pipe-pane -t "=${S[name]}:" "cat >> $(printf '%q' "$1/pane.log")" 2>/dev/null
  ses_save "$1"
}

# One runner process waits on a session at a time: two would each type the
# lines they owe and end the session under each other.
sole_waiter() { # <dir>
  local p=${S[waiter_pid]:-} s
  if [ -n "$p" ] && [ "$p" != $$ ] && s=$(plat_starttime "$p" 2>/dev/null) && [ "$s" = "${S[waiter_start]:-}" ]; then
    die "another runner process ($p) is waiting on this session"
  fi
  S[waiter_pid]=$$; S[waiter_start]=$(plat_starttime $$)
}

# claim_waiter runs under the machine lock: reload, judge and save are one
# step. The parent reloads after winning so its later saves keep that identity.
claim_waiter() { # <dir> <start|continue|wait>
  case $2 in
    start) [ ! -e "$1/session.kv" ] || die "start: $1 already holds a session; a failed step is rerun in a fresh directory" ;;
    *) ses_load "$1" || die "$2: $1 holds no session" ;;
  esac
  sole_waiter "$1"; ses_save "$1"
}
claim() { # <dir> <start|continue|wait>
  machine_init; locked claim_waiter "$1" "$2" || exit $?
  ses_load "$1" || die "$2: $1 holds no session"
}

abs_dir() { [ -d "$1" ] || die "no such directory: $1"; (cd "$1" && pwd -P); }
plain_path() { [[ $1 =~ ^[A-Za-z0-9_./@+,=:-]+$ ]] || die "a path given to a session may hold only letters, digits and _ . / @ + , = : - ; this one does not: $1"; }

# backend_ready <backend>: can a session start on it on this machine? Sets
# DECL, and CLI to the first line its version command printed on stdout (or
# stderr only when stdout is empty, so startup warnings on stderr do not
# pollute session.kv). rc 1, with WHY set, when it has no declaration or its
# version command exits non-zero (not found, not executable, timed out, failed).
# A declaration with no version command is taken at its word, and a CLI missing
# behind it shows as a session that dies at once.
backend_ready() {
  local ver out err rc errf
  CLI=""; WHY=""
  DECL=$(backend_decl "$1") || { WHY="no declaration for backend $1"; return 1; }
  ver=$(decl_get "$DECL" cmd.version 2>/dev/null) || return 0
  [ -n "$ver" ] || return 0
  errf=$(mktemp "${TMPDIR:-/tmp}/runner-ver.XXXXXX" 2>/dev/null) || { WHY="cannot create temporary file to check $1"; return 1; }
  out=$(plat_clean_host_env; exec timeout 10 sh -c "$ver" < /dev/null 2> "$errf"); rc=$?
  err=$(cat "$errf"); rm -f "$errf"
  case $rc in
    0) ;;
    127) [ -n "$err" ] || err=$out
         WHY="the $1 CLI is not installed: $ver: $(printf '%s\n' "$err" | tail -1)"; return 1 ;;
    124) WHY="the $1 version check timed out (exit 124)"; return 1 ;;
    126) WHY="the $1 CLI could not be executed (exit 126)"; return 1 ;;
    *)   WHY="the $1 version check failed (exit $rc)"; return 1 ;;
  esac
  CLI=$(awk 'NF { print; exit }' <<< "$out")
  [ -n "$CLI" ] || CLI=$(awk 'NF { print; exit }' <<< "$err")
  return 0
}

# copy_input <source> <destination>: every input is self-contained, and ends
# with the constraint every session is held to at a turn's end (turn-end.md).
copy_input() {
  cp "$1" "$2" || die "cannot write $2"
  { echo; cat "$RUNNER_ROOT/turn-end.md"; } >> "$2" || die "cannot write $2"
}

# finish <dir>: after wait_step.
finish() {
  echo "$OUTCOME"
  [ "$OUTCOME" = "done" ]
}

cmd_start() {
  local dir=$1; shift
  local topic="" role="" backend="" model="" effort="" cwd="" input="" ncmd="" name cmd tmpl hooks_src prompt ids k
  while [ $# -gt 0 ]; do
    [ $# -ge 2 ] || die "start: $1 needs a value"
    case $1 in
      --topic) topic=$2 ;; --role) role=$2 ;; --backend) backend=$2 ;; --model) model=$2 ;;
      --effort) effort=$2 ;; --cwd) cwd=$2 ;; --input) input=$2 ;; --notify) ncmd=$2 ;;
      *) die "start: unknown argument $1" ;;
    esac
    shift 2
  done
  for k in topic role backend model effort cwd input; do [ -n "${!k}" ] || die "start: --$k is required"; done
  [ -f "$input" ] || die "start: no such input file: $input"
  topic=$(abs_dir "$topic") || exit 2; cwd=$(abs_dir "$cwd") || exit 2
  mkdir -p "$dir" || die "cannot create $dir"
  dir=$(abs_dir "$dir") || exit 2
  plain_path "$dir"; plain_path "$cwd"; plain_path "$topic"; plain_path "$RUNNER_ROOT"
  [ ! -e "$dir/session.kv" ] || die "start: $dir already holds a session; a failed step is rerun in a fresh directory"
  name="$(basename "$topic")-$(basename "$dir")-$(printf '%s' "$dir" | cksum | cut -d' ' -f1)"
  ses_name_ok "$name" || die "start: the session's name would be '$name'; the topic's and the directory's names must be [A-Za-z0-9_-]+"
  backend_ready "$backend" || die "start: $WHY"
  S=([name]=$name [topic]=$topic [role]=$role [backend]=$backend [model]=$model [effort]=$effort [cwd]=$cwd
     [decl]=$DECL [notify_cmd]=$ncmd [step]=1 [state]=starting [ev_seen]=0 [waited]=0 [sock]=$(cfg tmux_socket))
  copy_input "$input" "$dir/input.1.md"
  claim "$dir" start
  if ! slot_take "$backend" "$dir"; then        # ended by `stop` while it waited in line
    S[started_t]=$(date +%s); S[step_t]=${S[started_t]}
    outcome "$dir" failed dead; echo "$OUTCOME"; return 1
  fi
  # the hook configuration is rendered per session; a declaration private to
  # this machine may name a template the runner ships
  hooks_src=$(decl_get "$DECL" hooks) || { slot_release "$backend" "$dir"; die "start: $DECL declares no hooks file"; }
  [ -f "$(dirname "$DECL")/$hooks_src" ] && hooks_src="$(dirname "$DECL")/$hooks_src" || hooks_src="$RUNNER_ROOT/backends/$hooks_src"
  sed -e "s|{RUNNER}|$RUNNER_ROOT|g" -e "s|{SESSION}|$dir|g" "$hooks_src" > "$dir/hooks.json" \
    || { slot_release "$backend" "$dir"; die "start: cannot render $hooks_src"; }
  tmpl=$(decl_get "$DECL" cmd.launch) || { slot_release "$backend" "$dir"; die "start: $DECL declares no cmd.launch"; }
  # the input reaches the CLI as one argument of constant shape: its text is
  # never on the command line, which the pane's shell parses
  prompt=$(printf '%q' "Read and execute $dir/input.1.md")
  cmd=$tmpl
  cmd=${cmd//\{model\}/"$model"}; cmd=${cmd//\{effort\}/"$effort"}; cmd=${cmd//\{cwd\}/"$cwd"}
  cmd=${cmd//\{topic\}/"$topic"}; cmd=${cmd//\{session\}/"$dir"}; cmd=${cmd//\{hooks\}/"$dir/hooks.json"}
  cmd=${cmd//\{runner\}/"$RUNNER_ROOT"}; cmd=${cmd//\{prompt\}/"$prompt"}
  if [[ $cmd =~ [{][a-z]+[}] ]]; then slot_release "$backend" "$dir"; die "start: cmd.launch has a placeholder the runner does not fill: $cmd"; fi
  # the CLI's build, which a step that fails or is handed back reports
  [ -z "$CLI" ] || S[cli]=$CLI
  S[started_t]=$(date +%s); S[step_t]=${S[started_t]}; S[state]=running; ses_save "$dir"
  if ! ids=$(ses_spawn "${S[sock]}" "$name" "$cmd" "$dir"); then
    # the CLI is not there, or it ran and exited at once: judged as any other dead pane
    if result_ok "$dir"; then outcome "$dir" "done"; else outcome "$dir" failed dead; fi
    echo "$OUTCOME"; [ "$OUTCOME" = "done" ]; return
  fi
  while IFS= read -r k; do S[${k%%=*}]=${k#*=}; done <<< "$ids"
  locked server_add "${S[socket]}" || { ses_end "${S[socket]}" "$name" "$dir"; slot_release "$backend" "$dir"; die "start: cannot add its tmux server to $MACHINE_STATE/servers; its session is ended"; }
  ses_save "$dir"
  wait_step "$dir"
  finish "$dir"
}

cmd_continue() {
  local dir input="" n
  dir=$(abs_dir "$1") || exit 2; shift
  while [ $# -gt 0 ]; do
    [ $# -ge 2 ] || die "continue: $1 needs a value"
    case $1 in --input) input=$2 ;; *) die "continue: unknown argument $1" ;; esac
    shift 2
  done
  [ -f "$input" ] || die "continue: --input names no file"
  ses_load "$dir" || die "continue: $dir holds no session"
  [ "${S[state]}" = idle ] && alive || die "continue: the session did not finish its last step or is gone; the next step goes to a fresh session"
  claim "$dir" continue
  n=${S[step]}
  # each move is skipped when a run cut short already made it
  [ ! -e "$dir/result.kv" ] || mv "$dir/result.kv" "$dir/result.$n.kv" || die "continue: cannot move step $n's result aside"
  [ ! -e "$dir/outcome.kv" ] || mv "$dir/outcome.kv" "$dir/outcome.$n.kv" || die "continue: cannot move step $n's outcome aside"
  n=$((n + 1)); copy_input "$input" "$dir/input.$n.md"
  S[step]=$n; S[reminded]=""; S[waited]=0; S[state]=running
  # the step's clock starts when the runner begins to wait on it: the time in
  # line for a slot is held out of it, like any time the step is not waited on
  S[step_t]=$(date +%s); S[held_t]=${S[step_t]}
  owe "$dir" input "Read and execute $dir/input.$n.md"      # the step begins when this line is typed
  slot_take "${S[backend]}" "$dir" || { outcome "$dir" failed dead; finish "$dir"; return; }
  wait_step "$dir"
  finish "$dir"
}

cmd_wait() {
  local dir
  dir=$(abs_dir "$1") || exit 2
  ses_load "$dir" || die "wait: $dir holds no session"
  case ${S[state]} in
    starting|running|waiting|held) ;;
    *) die "wait: no step is in progress in $dir (state ${S[state]})" ;;
  esac
  claim "$dir" wait
  [ -n "${S[started_t]:-}" ] || { S[started_t]=$(date +%s); S[step_t]=${S[started_t]}; }
  if ! adopt "$dir"; then        # the session never came to exist, or is gone without a trace
    if result_ok "$dir"; then outcome "$dir" "done"; else outcome "$dir" failed dead; fi
    finish "$dir"; return
  fi
  [ "${S[state]}" = waiting ] || S[state]=running; ses_save "$dir"     # a followed quota wait goes on
  slot_take "${S[backend]}" "$dir" || { outcome "$dir" failed dead; finish "$dir"; return; }
  wait_step "$dir"
  finish "$dir"
}

cmd_stop() {
  local dir
  dir=$(abs_dir "$1") || exit 2
  ses_load "$dir" || die "stop: $dir holds no session"
  machine_init
  adopt "$dir" || true
  if alive; then
    save_screen "$dir" > /dev/null
    ses_end "${S[socket]}" "${S[name]}" "$dir" || die "stop: could not end ${S[name]}"
  fi
  S[state]=ended; ses_save "$dir"
  slot_release "${S[backend]}" "$dir"
  echo "$PROG: ended ${S[name]}"
}

cmd_peek() {
  local dir
  dir=$(abs_dir "$1") || exit 2
  ses_load "$dir" || die "peek: $dir holds no session"
  if [ -z "${S[socket]:-}" ] || ! tmux -S "${S[socket]}" has-session -t "=${S[name]}" 2>/dev/null; then
    echo "$PROG: ${S[name]} is gone; what it printed is in $dir/pane.log"; return 0
  fi
  ses_holds "${S[socket]}" "${S[name]}" "$dir" || die "peek: a session of another directory has this one's name; what this one printed is in $dir/pane.log"
  if [ "${2:-}" = --attach ]; then echo "tmux -S ${S[socket]} attach -r -t '=${S[name]}'"
  else ses_capture "${S[socket]}" "${S[name]}"; fi
}

# status: the machine's panel, drawn like the stages' monitors: each backend's
# running steps against its limit and until when a quota limit closes it, and
# each live session on the configured tmux server and every one the runner
# used, with its topic, role, state and clock, and its read-only attach command
cmd_status() {
  local f b until dir now drew=0 how n=0
  machine_init
  . "$RUNNER_ROOT/lib/panel.sh"
  panel_color 0; now=$(date +%s)
  panel_head "runner · this machine" "$MACHINE_STATE" 0 "$now"
  for f in "$MACHINE_STATE"/slots/*; do
    [ -e "$f" ] || continue
    b=$(basename "$f")
    until=$(closed_until "$b") && until=" · $(paint '1;33' "closed until $(at "$until" '%H:%M')") by a quota limit" || until=""
    row "$b" "$(slots_in_use "$b") of $(slot_limit "$b") running$until"
  done
  [ "$drew" -eq 1 ] || row backends "none has run a session"
  sep
  while read -r f dir; do      # a session's name, and the directory it holds
    [ -n "$dir" ] || { row "$f" "started by another version of the runner"; n=$((n + 1)); continue; }
    ses_read "$dir" && ses_live || continue
    case ${PSES[state]:-} in
      running|starting) how="step ${PSES[step]:-?} running $(dur $((now - ${PSES[step_t]:-$now})))" ;;
      waiting) how="step ${PSES[step]:-?} waiting out a quota limit" ;;
      held)    how="step ${PSES[step]:-?} handed back" ;;
      *)       how="kept between steps" ;;
    esac
    row "$(basename "${PSES[topic]:-?}")" "$(basename "$dir") · ${PSES[role]:-?} · ${PSES[backend]:-?} · $how"
    printf '            %s\n' "$(attach_cmd)"; n=$((n + 1))
  done < <({ tmux -L "$(cfg tmux_socket)" list-sessions -F '#{socket_path}' 2>/dev/null | head -1; cat "$MACHINE_STATE/servers" 2>/dev/null; } \
             | awk '!seen[$0]++' | while read -r f; do tmux -S "$f" list-sessions -F '#{session_name} #{@wf_dir}' 2>/dev/null; done)
  [ "$n" -gt 0 ] || row sessions "none is live"
  panel_foot "reads the runner's state on this machine only · writes nothing"
}

usage="usage: run.sh start <session dir> --topic … --role … --backend … --model … --effort … --cwd … --input … | continue <session dir> --input … | wait|stop|peek <session dir> | status | declares <backend> <key> | ready <backend>... | notify <page|info> <event> <message> [--notify <command>]"
case ${1:-} in
  start)    [ $# -ge 2 ] || die "$usage"; shift; cmd_start "$@" ;;
  continue) [ $# -ge 2 ] || die "$usage"; shift; cmd_continue "$@" ;;
  wait)     [ $# -eq 2 ] || die "$usage"; cmd_wait "$2" ;;
  stop)     [ $# -eq 2 ] || die "$usage"; cmd_stop "$2" ;;
  peek)     [ $# -ge 2 ] || die "$usage"; cmd_peek "$2" "${3:-}" ;;
  status)   cmd_status ;;
  declares) [ $# -eq 3 ] || die "$usage"
            DECL=$(backend_decl "$2") || die "declares: no declaration for backend $2"
            decl_get "$DECL" "$3" ;;
  ready)    [ $# -ge 2 ] || die "$usage"; shift; rc=0
            for b in "$@"; do backend_ready "$b" || { echo "$PROG: $WHY"; rc=1; }; done
            exit "$rc" ;;
  notify)   [ $# -eq 4 ] || { [ $# -eq 6 ] && [ "$5" = --notify ]; } || die "$usage"
            case $2 in page|info) ;; *) die "notify: the level is page or info" ;; esac
            if notify "$2" "$3" "$4" "${6:-}"; then echo "$PROG: sent"; else echo "$PROG: no notification command took the notice"; exit 1; fi ;;
  *) die "$usage" ;;
esac
