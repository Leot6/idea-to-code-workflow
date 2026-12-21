#!/usr/bin/env bash
# platform.sh — the one home of what differs between the two hosts: Linux
# (procfs) and macOS (none). Sourced, never run.
#   plat_starttime <pid>   a process's start identity (digits); rc 1 when gone.
#                          A pid alone can be reused; pid plus this cannot.
#   plat_proc_table        "pid ppid cpu_ticks" for every process, the ticks
#                          of its exited children counted with its own on
#                          Linux; on macOS ps can lose them
#   plat_clk_tck           cpu ticks per second, the unit of plat_proc_table
#   plat_user_systemd      rc 0 when Linux user systemd can start a transient
#                          scope; rc 1 otherwise (macOS, containers, restricted)
#   plat_clean_host_env    unset parent agent-runtime variables before spawning
#                          a detached supervisor or tmux server; keeps proxy,
#                          path, XDG_* and standalone CLAUDE_CONFIG_DIR settings
# On macOS one command the runner calls, timeout, does not exist; its
# stand-in in compat/darwin/ is put first on PATH there and nowhere else.
[ -n "${_RUNNER_PLATFORM_LOADED:-}" ] && return 0
_RUNNER_PLATFORM_LOADED=1

plat_clean_host_env() {
  [ -z "${CLAUDECODE:-}${CLAUDE_CODE_SESSION_ID:-}${CLAUDE_CODE_ENTRYPOINT:-}" ] || unset CLAUDE_CONFIG_DIR
  unset CLAUDECODE CLAUDE_CODE_ENTRYPOINT CLAUDE_AGENT_SDK_VERSION \
        CLAUDE_CODE_SESSION_ID CLAUDE_CODE_HOST_SESSION_ID \
        CLAUDE_CODE_CHILD_SESSION CLAUDE_CODE_SESSION_ATTENDED \
        CLAUDE_CODE_MESSAGING_SOCKET CLAUDE_CODE_MESSAGING_TOKEN \
        CLAUDE_CODE_EXECPATH CLAUDE_CODE_DESKTOP_APP_VERSION \
        CLAUDE_EFFORT CLAUDE_PID CODEX_INTERNAL_ORIGINATOR_OVERRIDE
}

if [ "$(uname -s 2>/dev/null)" = Darwin ]; then

  # ps's lstart is second-grained wall time: a pid reused inside one second is
  # the one identity it cannot tell apart, far below the wait loop's grain.
  plat_starttime() {
    local s
    case "$1" in ''|*[!0-9]*) return 1 ;; esac
    s=$(LC_ALL=C ps -o lstart= -p "$1" 2>/dev/null) || return 1
    [ -n "$s" ] || return 1
    LC_ALL=C date -j -f '%a %b %e %T %Y' "$s" '+%s' 2>/dev/null
  }
  # ps reports cumulative cpu as [[dd-]hh:]mm:ss.cc; rendered in hundredths.
  # -S asks for exited children's time too; on macOS 12 it added none
  # (measured), so this total can lose a child's cpu when the child exits.
  plat_proc_table() {
    LC_ALL=C ps -S -A -o pid= -o ppid= -o time= 2>/dev/null | awk '
      { t = $3; d = 0
        if (index(t, "-")) { split(t, dd, "-"); d = dd[1]; t = dd[2] }
        n = split(t, p, ":"); s = 0
        for (i = 1; i <= n; i++) s = s * 60 + p[i]
        printf "%s %s %d\n", $1, $2, (d * 86400 + s) * 100 + 0.5 }'
  }
  plat_clk_tck() { printf '100\n'; }
  plat_user_systemd() { return 1; }
  _plat_compat="$(cd "$(dirname "${BASH_SOURCE[0]}")/../compat/darwin" && pwd)"
  case ":$PATH:" in *":$_plat_compat:"*) ;; *) PATH="$_plat_compat:$PATH"; export PATH ;; esac

else

  # field 22 of /proc/<pid>/stat, read after the command name's closing paren
  # (the name may hold spaces): jiffies since boot, unique per pid.
  plat_starttime() {
    case "$1" in ''|*[!0-9]*) return 1 ;; esac
    [ -r "/proc/$1/stat" ] || return 1
    awk '{ s = $0; sub(/^[^)]*\) /, "", s); split(s, f, " "); print f[20] }' "/proc/$1/stat"
  }
  # utime + stime, plus cutime + cstime (what its waited-for children used),
  # in jiffies; ppid is the field after the state letter.
  plat_proc_table() {
    cat /proc/[0-9]*/stat 2>/dev/null | awk '
      { pid = $1; line = $0; sub(/^[^(]*\(/, "", line); sub(/^.*\) /, "", line)
        split(line, f, " "); print pid, f[2], f[12] + f[13] + f[14] + f[15] }'
  }
  plat_clk_tck() {
    local c
    c=$(getconf CLK_TCK 2>/dev/null)
    case "$c" in ''|*[!0-9]*) c=100 ;; esac
    printf '%s\n' "$c"
  }
  plat_user_systemd() {
    [ -n "${XDG_RUNTIME_DIR:-}" ] && [ -S "$XDG_RUNTIME_DIR/systemd/private" ] \
      && timeout 5 systemd-run --user --quiet --scope -- true > /dev/null 2>&1 < /dev/null
  }

fi
