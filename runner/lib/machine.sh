#!/usr/bin/env bash
# machine.sh — what is shared by every topic on this machine: the runner's
# configuration, how many sessions run on a backend at once, until when a
# backend is closed by a quota limit, and the tmux servers it used. Sourced.
#
# The state lives outside every repository, in
#   ${XDG_STATE_HOME:-~/.local/state}/workflows/runner/
#     lock                 every read-judge-write below happens under it
#     slots/<backend>/<n>  one file per running step: the session's directory
#     servers              every tmux server a session was started on, by its socket's path
# A quota limit belongs to an account, not to a topic, so a topic's own files
# cannot hold any of this.

MACHINE_CONFIG="${XDG_CONFIG_HOME:-$HOME/.config}/workflows/runner.kv"
MACHINE_STATE="${XDG_STATE_HOME:-$HOME/.local/state}/workflows/runner"

# cfg <key> -> the machine configuration's value, else defaults.kv's; rc 1 when neither has it
cfg() {
  local f v
  for f in "$MACHINE_CONFIG" "$RUNNER_ROOT/defaults.kv"; do
    [ -f "$f" ] || continue
    v=$(awk -v k="$1" 'index($0, k "=") == 1 { print substr($0, length(k) + 2); found = 1; exit } END { exit !found }' "$f") && { printf '%s\n' "$v"; return 0; }
  done
  return 1
}

# slot_limit <backend> -> how many of its sessions may run at once
slot_limit() { cfg "parallel.$1" || cfg parallel; }

machine_init() {
  mkdir -p "$MACHINE_STATE/slots" || die "cannot create $MACHINE_STATE"
}

# locked <command>...: run it holding the machine lock: flock(2) on the
# subshell's descriptor, released when the holder dies, so it cannot go stale.
locked() {
  ( perl -MFcntl=:flock -e 'open(my $l, ">&=", 9) or exit 1; flock($l, LOCK_EX) or exit 1' || exit 99; "$@" ) 9> "$MACHINE_STATE/lock"
}

# backend_decl <backend> -> the declaration file.
backend_decl() {
  local f
  for f in "${MACHINE_CONFIG%/*}/backends/$1.kv" "$RUNNER_ROOT/backends/$1.kv"; do
    [ -f "$f" ] && { printf '%s\n' "$f"; return 0; }
  done
  return 1
}

# Does the step that holds a slot still run? It does while the process that
# took the slot lives, or while its session's pane lives and the session's own
# record says a step is in progress. The first covers the moment between
# taking the slot and the pane existing.
_slot_held() { # <slot file>
  local dir pid start s
  dir=$(sed -n 's/^dir=//p' "$1"); pid=$(sed -n 's/^pid=//p' "$1"); start=$(sed -n 's/^start=//p' "$1")
  s=$(plat_starttime "$pid" 2>/dev/null) && [ "$s" = "$start" ] && return 0
  [ -f "$dir/session.kv" ] || return 1
  case $(sed -n 's/^state=//p' "$dir/session.kv") in running|waiting) ;; *) return 1 ;; esac
  ses_alive "$(sed -n 's/^pane_pid=//p' "$dir/session.kv")" "$(sed -n 's/^pane_start=//p' "$dir/session.kv")" \
            "$(sed -n 's/^server_pid=//p' "$dir/session.kv")" "$(sed -n 's/^server_start=//p' "$dir/session.kv")"
}

# closed_until <backend> [<except dir>] -> until when no step starts on it,
# when still ahead, else rc 1: quota_wait after the latest wait that a session
# still holding its slot follows; the except dir's own wait does not count.
closed_until() {
  local f dir h t=0
  for f in "$MACHINE_STATE/slots/$1"/*; do
    [ -e "$f" ] && _slot_held "$f" || continue
    dir=$(sed -n 's/^dir=//p' "$f")
    [ "$dir" != "${2:-}" ] && [ "$(sed -n 's/^state=//p' "$dir/session.kv" 2>/dev/null)" = waiting ] || continue
    h=$(sed -n 's/^held_t=//p' "$dir/session.kv"); [ "$h" -le "$t" ] || t=$h
  done
  t=$(( t + $(cfg quota_wait) )); [ "$t" -gt "$(date +%s)" ] && printf '%s\n' "$t"
}

# One attempt to take a slot, to be run under the lock: judging who holds a
# slot, displacing a dead holder and taking it are one step.
# rc 0 taken · 1 none free · 2 the backend is closed
_slot_try() { # <backend> <session dir> <limit>
  local b=$1 dir=$2 limit=$3 i f
  closed_until "$b" "$dir" > /dev/null && return 2      # a session's own quota wait does not hold it back
  mkdir -p "$MACHINE_STATE/slots/$b"
  for f in "$MACHINE_STATE/slots/$b"/*; do          # this session's own slot, still held
    [ -e "$f" ] || continue
    [ "$(sed -n 's/^dir=//p' "$f")" = "$dir" ] && { printf 'dir=%s\npid=%s\nstart=%s\n' "$dir" $$ "$(plat_starttime $$)" > "$f"; return 0; }
  done
  for ((i = 1; i <= limit; i++)); do
    f="$MACHINE_STATE/slots/$b/$i"
    if [ -e "$f" ] && _slot_held "$f"; then continue; fi
    printf 'dir=%s\npid=%s\nstart=%s\n' "$dir" $$ "$(plat_starttime $$)" > "$f"
    return 0
  done
  return 1
}

# slot_take <backend> <session dir>: wait in line until a slot is free and
# the backend is open, then hold one. Says once why it waits. rc 1: the
# session was ended by `stop` while it waited.
slot_take() {
  local b=$1 dir=$2 limit poll rc said=""
  limit=$(slot_limit "$b")
  poll=$(cfg poll)
  while :; do
    [ "$(sed -n 's/^state=//p' "$dir/session.kv" 2>/dev/null)" != ended ] || return 1
    locked _slot_try "$b" "$dir" "$limit"; rc=$?
    case $rc in
      0) return 0 ;;
      1) [ -n "$said" ] || echo "$PROG: waiting for one of the $limit session slot(s) on $b" >&2 ;;
      2) [ -n "$said" ] || echo "$PROG: $b is closed by a quota limit until $(closed_until "$b" "$dir"); waiting" >&2 ;;
      *) die "cannot take the machine lock" ;;
    esac
    said=1; sleep "$poll"
  done
}

_slot_drop() { # <backend> <session dir>
  local f
  for f in "$MACHINE_STATE/slots/$1"/*; do
    [ -e "$f" ] || continue
    [ "$(sed -n 's/^dir=//p' "$f")" = "$2" ] && rm -f "$f"
  done
  return 0
}
slot_release() { locked _slot_drop "$1" "$2"; }

# server_add <tmux socket path>, under the lock: a session started on it is
# found there whatever server the configuration or TMUX_TMPDIR names later
server_add() { grep -qxF -- "$1" "$MACHINE_STATE/servers" 2>/dev/null || printf '%s\n' "$1" >> "$MACHINE_STATE/servers"; }

# notify <level> <event> <message> [<command in place of the machine's>]
# level: page (a person is needed) or info. Best effort: rc 1 when nothing
# took the message; the caller decides whether that matters. A notifier the
# runner ships, in notify/, is found by its bare name; what a command says on
# stderr, why it sent nothing, reaches the caller.
notify() {
  local cmd=${4:-} msg
  [ -n "$cmd" ] || cmd=$(cfg notify.cmd) || return 1
  [ -n "$cmd" ] || return 1
  msg=$(printf '%s' "$3" | tr '\n\t' '  ')
  PATH="$RUNNER_ROOT/notify:$PATH" NOTIFY_LEVEL=$1 timeout 30 bash -c "$cmd \"\$1\" \"\$2\"" _ "$2" "$msg" > /dev/null
}
