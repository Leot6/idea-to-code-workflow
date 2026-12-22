#!/usr/bin/env bash
# tmux.sh — a session is one interactive CLI in one tmux window on the runner's
# own tmux server. This file starts one, reads its screen, types into it and
# ends it; it decides nothing about what a session should do. Sourced.
#
# What every function here holds to:
#   - targets are exact: "=<name>:" for a pane, "=<name>" for a session; a
#     session name is [A-Za-z0-9_-]+, because a ':' or a glob redirects a target
#   - text is typed only into an input line the caller saw EMPTY, as literal
#     text; its Enter is a key of its own, and navigation keys are never sent
#   - a screen is read as two captures a short moment apart; only what both
#     show is believed
#   - a process is the one recorded only while its pid still has the start
#     identity recorded with it
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/platform.sh"

# decl_get <declaration> <key> -> value; rc 1 when absent. A value may write
# bytes as \xNN (a no-break space is \xC2\xA0); they are made real here so the
# patterns match them under LC_ALL=C.
decl_get() {
  local v
  v=$(awk -v k="$2" 'index($0, k "=") == 1 { v = substr($0, length(k) + 2); found = 1 } END { if (!found) exit 1; print v }' "$1") || return 1
  printf '%b\n' "$v"
}
# decl_names <declaration> <prefix> -> the rest of every key that starts with it
decl_names() {
  awk -v p="$2" 'index($0, p) == 1 { k = substr($0, length(p) + 1); sub(/=.*/, "", k); print k }' "$1"
}

ses_name_ok() { [[ $1 =~ ^[A-Za-z0-9_-]+$ ]]; }

# ses_spawn <tmux socket name> <session name> <command line> <session dir>
# Prints the session's identity as kv lines: socket, pane_pid, pane_start,
# server_pid, server_start. The command line is ONE string the pane's shell
# parses. The window is 220x50 and stays so: with tmux's default sizing any
# client that attaches, read-only included, resizes the pane for good, and
# every declared screen text is measured at this width. The session holds its
# directory as @wf_dir from its first moment, and its pane is logged there.
ses_spawn() {
  local sock=$1 name=$2 cmd=$3 dir=$4 t pane_pid server_pid path
  ses_name_ok "$name" || { echo "session name '$name' is not [A-Za-z0-9_-]+" >&2; return 2; }
  t=(tmux -L "$sock")
  # the first session starts the server; when reusing an existing server, the
  # pane still inherits that server's environment, so each pane starts with a
  # POSIX prelude reflecting THIS caller's cleaned intent (runtime vars unset;
  # standalone CLAUDE_CONFIG_DIR preserved when set in a plain shell, unset
  # otherwise). On Linux with user systemd, a new server starts in its own
  # transient scope so stopping the caller's scope does not kill it.
  (
    local pre
    if [ -n "${CALLER_LC_ALL_SET:-}" ]; then export LC_ALL=$CALLER_LC_ALL; else unset LC_ALL; fi
    [ -z "${CALLER_PATH:-}" ] || PATH=$CALLER_PATH
    plat_clean_host_env
    if [ -n "${CLAUDE_CONFIG_DIR+x}" ]; then
      pre="export CLAUDE_CONFIG_DIR='${CLAUDE_CONFIG_DIR//\'/\'\\\'\'}'; unset $_HOST_ENV_VARS; "
    else
      pre="unset CLAUDE_CONFIG_DIR $_HOST_ENV_VARS; "
    fi
    if ! "${t[@]}" list-sessions > /dev/null 2>&1 && plat_user_systemd; then
      exec systemd-run --user --quiet --scope -- "${t[@]}" new-session -d -s "$name" -x 220 -y 50 "$pre$cmd" \; set-option -t "=$name:" @wf_dir "$dir" > /dev/null
    fi
    exec "${t[@]}" new-session -d -s "$name" -x 220 -y 50 "$pre$cmd" \; set-option -t "=$name:" @wf_dir "$dir"
  ) || { echo "tmux could not start session $name" >&2; return 1; }
  if ! "${t[@]}" set-option -w -t "=$name:" window-size manual 2>/dev/null; then
    if ! "${t[@]}" has-session -t "=$name" 2>/dev/null; then
      echo "the session's command exited at once; the CLI is probably not installed or not on PATH: $cmd" >&2
    else
      echo "cannot fix the window size of $name (needs tmux 2.9 or later; this is $(tmux -V 2>/dev/null))" >&2
      "${t[@]}" kill-session -t "=$name" 2>/dev/null
    fi
    return 1
  fi
  "${t[@]}" pipe-pane -t "=$name:" -o "cat >> $(printf '%q' "$dir/pane.log")" 2>/dev/null || true
  pane_pid=$("${t[@]}" display-message -p -t "=$name:" '#{pane_pid}' 2>/dev/null)
  server_pid=$("${t[@]}" display-message -p -t "=$name:" '#{pid}' 2>/dev/null)
  path=$("${t[@]}" display-message -p -t "=$name:" '#{socket_path}' 2>/dev/null)
  [ -n "$pane_pid" ] && [ -n "$server_pid" ] && [ -n "$path" ] || { echo "session $name ended before it could be read: its command exited at once" >&2; return 1; }
  printf 'socket=%s\npane_pid=%s\npane_start=%s\nserver_pid=%s\nserver_start=%s\n' \
    "$path" "$pane_pid" "$(plat_starttime "$pane_pid" || echo 0)" "$server_pid" "$(plat_starttime "$server_pid" || echo 0)"
}

# ses_alive <pane pid> <pane start> <server pid> <server start> -> rc 0 alive.
# The CLI is the pane's own command, so a CLI that exits takes the pane with it.
ses_alive() {
  local s
  s=$(plat_starttime "$1" 2>/dev/null) && [ "$s" = "$2" ] || return 1
  s=$(plat_starttime "$3" 2>/dev/null) && [ "$s" = "$4" ] || return 1
}

ses_holds() { [ "$(tmux -S "$1" display-message -p -t "=$2:" '#{@wf_dir}' 2>/dev/null)" = "$3" ]; }   # <socket> <name> <dir> -> rc 0 when that session holds that directory
ses_capture() { [ -z "${3:-}" ] || ses_holds "$@" || return 1; tmux -S "$1" capture-pane -p -t "=$2:" 2>/dev/null; }   # <socket> <name> [<dir>] -> the visible screen; given a dir, only of the session holding it
ses_history() { tmux -S "$1" capture-pane -p -S - -t "=$2:" 2>/dev/null; }     # <socket> <name> -> the whole scrollback

# The first n display cells of a line. A UTF-8 continuation byte is no cell; a
# wide character counts as one, so the prefix can only come out longer than
# the terminal drew, which can add text to the emptiness test and never remove
# any: a false "occupied" refuses to type, a false "empty" would fuse two texts.
_cells() { # <n> <line>
  LC_ALL=C awk -v n="$1" '
    { o = ""; c = 0; i = 1
      while (i <= length($0) && c < n) {
        ch = substr($0, i, 1)
        if (ch ~ /[\200-\277]/) { o = o ch; i++; continue }
        o = o ch; c++; i++
      }
      while (i <= length($0) && substr($0, i, 1) ~ /[\200-\277]/) { o = o substr($0, i, 1); i++ }
      print o }' <<< "$2"
}

# Two captures, the declared settle time apart, into the two named variables.
ses_frames() { # <declaration> <socket> <name> <var1> <var2>; rc 1 when a capture failed
  local _a _b settle
  settle=$(decl_get "$1" frame_settle 2>/dev/null) || settle=""
  case $settle in ''|*[!0-9.]*) settle=0.4 ;; esac
  _a=$(ses_capture "$2" "$3") || return 1
  sleep "$settle"
  _b=$(ses_capture "$2" "$3") || return 1
  printf -v "$4" '%s' "$_a"; printf -v "$5" '%s' "$_b"
}

# Do the two frames differ where it counts? Only the screen from its first
# line to the last input line is compared: the status line under the input
# line repaints on its own (a timer, a token count) and is not output.
frames_differ() { # <input-line pattern or ''> <frame1> <frame2> -> rc 0 they differ
  local re=$1 c1 c2
  if [ -n "$re" ]; then
    c1=$(grep -nE "$re" <<< "$2" | tail -1 | cut -d: -f1)
    c2=$(grep -nE "$re" <<< "$3" | tail -1 | cut -d: -f1)
    if [ -n "$c1" ] && [ "$c1" = "$c2" ]; then
      [ "$(sed -n "1,${c1}p" <<< "$2")" != "$(sed -n "1,${c2}p" <<< "$3")" ]
      return
    fi
  fi
  [ "$2" != "$3" ]
}

# Is the input line empty? It is the cursor's question, not the text's: a hint
# is drawn after the cursor and a person's typing stands before it, and a
# capture shows both alike. So the input line is cut at the cursor and the
# "empty" pattern is tried on what is left.
# rc 0 empty · 1 it holds text · 2 no input line on the screen
input_empty() { # <declaration> <frame> <cursor x> <cursor y>
  local decl=$1 frame=$2 cx=$3 cy=$4 line_re empty_re line
  empty_re=$(decl_get "$decl" sig.input_empty 2>/dev/null) || return 2
  line_re=$(decl_get "$decl" sig.input_line 2>/dev/null) || return 2
  case "$cx.$cy" in *[!0-9.]*|.) cx="" ;; esac
  if [ -n "$cx" ]; then
    line=$(sed -n "$((cy + 1))p" <<< "$frame")
    if grep -qE "$line_re" <<< "$line"; then
      grep -qE "$empty_re" <<< "$(_cells "$cx" "$line")" && return 0
      return 1
    fi
  fi
  line=$(grep -E "$line_re" <<< "$frame" | tail -1)
  [ -n "$line" ] || return 2
  grep -qE "$empty_re" <<< "$line" && return 0
  return 1
}

# A person is at this session when a client that can type is attached; a
# read-only client (attach -r) is someone looking.
person_attached() { # <socket> <name> -> rc 0 yes
  grep -qx 0 <<< "$(tmux -S "$1" list-clients -t "=$2:" -F '#{client_readonly}' 2>/dev/null)"
}

# ses_screen <declaration> <socket> <name> -> what the screen shows, as
# ses_class names it, from two captures and the cursor.
ses_screen() {
  local f1 f2 cx="" cy=""
  ses_frames "$1" "$2" "$3" f1 f2 || { echo unknown; return 0; }
  read -r cx cy < <(tmux -S "$2" display-message -p -t "=$3:" '#{cursor_x} #{cursor_y}' 2>/dev/null) || true
  ses_class "$1" "$f1" "$f2" "$cx" "$cy"
}

# ses_class <declaration> <frame 1> <frame 2> <cursor x> <cursor y> -> one word:
#   moving        output is flowing between the two reads
#   working       the declared working text is shown
#   dialog.<name> a declared dialog
#   retrying      the CLI is running its own retries
#   quota_wait · quota · overloaded · api
#                 the input line is empty and the backend's own words say it
#                 waits a quota limit out by itself, or why it stopped; looked
#                 for on the whole visible screen: they land in the transcript
#   empty         the input line is empty and nothing else is said
#   typed         the input line holds text
#   unknown       no input line and nothing declared
# What a session printed earlier stays on screen as transcript, above the last
# input line, and is not the present state. So a dialog is looked for from
# that line down (a dialog draws its choice as such a line), and the working
# and retrying texts there and in the last line with text above it, where one
# CLI draws them.
ses_class() {
  local decl=$1 f1=$2 f2=$3 line_re name sig region live ln rc
  line_re=$(decl_get "$decl" sig.input_line 2>/dev/null) || line_re=""
  if frames_differ "$line_re" "$f1" "$f2"; then echo moving; return 0; fi
  ln=""; [ -z "$line_re" ] || ln=$(grep -nE "$line_re" <<< "$f2" | tail -1 | cut -d: -f1)
  region=$f2; live=$f2
  if [ -n "$ln" ]; then
    region=$(tail -n +"$ln" <<< "$f2")
    live=$(awk -v n="$ln" 'NR < n && !/^[ \t]*$/ { l = $0 } END { print l }' <<< "$f2")$'\n'$region
  fi
  while IFS= read -r name; do
    [ -n "$name" ] || continue
    sig=$(decl_get "$decl" "sig.dialog.$name") || continue
    if grep -qE "$sig" <<< "$region"; then echo "dialog.$name"; return 0; fi
  done < <(decl_names "$decl" sig.dialog.)
  sig=$(decl_get "$decl" sig.working 2>/dev/null) || sig=""
  if [ -n "$sig" ] && grep -qE "$sig" <<< "$live"; then echo working; return 0; fi
  sig=$(decl_get "$decl" sig.retrying 2>/dev/null) || sig=""
  if [ -n "$sig" ] && grep -qE "$sig" <<< "$live"; then echo retrying; return 0; fi
  input_empty "$decl" "$f2" "$4" "$5"; rc=$?
  case $rc in
    0) for name in quota_wait quota overloaded api; do
         sig=$(decl_get "$decl" "sig.$name" 2>/dev/null) || continue
         if [ -n "$sig" ] && grep -qE "$sig" <<< "$f2"; then echo "$name"; return 0; fi
       done
       echo empty ;;
    1) echo typed ;;
    *) echo unknown ;;
  esac
}

# ses_nobody <server option>...: sets NOBODY to the send-keys words that name
# no client. Since tmux 3.7 send-keys refuses while its client is read-only,
# and a command run from outside tmux takes an attached client as its own:
# someone looking (attach -r) would stop all typing. A -c that names no client
# leaves none, as when nobody is attached. The server parses it, and one older
# than 3.4, still running after tmux was upgraded, refuses it: its own version
# decides, asked once per server. Every release names its version in digits;
# one that does not ("master") is a build from the source, new.
ses_nobody() {
  [ "${_ses_nobody:-}" != "$*" ] || return 0
  local v; v=$(tmux "$@" display-message -p '#{version}' 2>/dev/null); NOBODY=()
  [ -n "$v" ] || return 0
  _ses_nobody=$*; NOBODY=(-c nobody)
  if [[ $v =~ ([0-9]+)\.([0-9]+) ]] && [ $((10#${BASH_REMATCH[1]} * 100 + 10#${BASH_REMATCH[2]})) -lt 304 ]; then NOBODY=(); fi
}

# ses_type <socket> <name> <text>: type one line, without its Enter, and give
# the CLI a moment to draw it. The caller has just seen the input line empty,
# and presses the Enter once it sees the line stand there. rc 0 typed.
ses_type() { ses_nobody -S "$1"; tmux -S "$1" send-keys "${NOBODY[@]}" -t "=$2:" -l -- "$3" && sleep 0.3; }

# ses_keys <socket> <name> <key>...: press declared keys (a dialog's answer),
# one at a time: a dialog redraws between a move and its confirmation.
ses_keys() {
  local s=$1 n=$2 k; shift 2; ses_nobody -S "$s"
  for k in "$@"; do tmux -S "$s" send-keys "${NOBODY[@]}" -t "=$n:" "$k" 2>/dev/null || return 1; sleep 0.3; done
}

# ses_end <socket> <name> <dir>: end the session when it holds that directory;
# a session of that name holding another is not this one. A recorded socket
# that is gone is not proof the session is gone, and no server is started to
# find out. rc 0 ended or already gone · 1 another's · 3 the socket is gone
ses_end() {
  [ -S "$1" ] || { echo "the recorded tmux socket $1 is gone; inspect by hand" >&2; return 3; }
  tmux -S "$1" has-session -t "=$2" 2>/dev/null || return 0
  ses_holds "$1" "$2" "$3" || { echo "the tmux session $2 is not $3's; it is left as it is" >&2; return 1; }
  tmux -S "$1" kill-session -t "=$2"
}

# The cpu ticks the process tree under a pid has used (unit: plat_clk_tck),
# children that have already exited included where plat_proc_table counts
# them: work made of many short processes is work.
tree_cpu() { # <root pid>
  plat_proc_table | awk -v root="$1" '
    { ppid[$1] = $2; cpu[$1] = $3 }
    END {
      total = 0; queue[0] = root; head = 0; tail = 1; seen[root] = 1
      while (head < tail) {
        p = queue[head++]; total += cpu[p]
        for (c in ppid) if (ppid[c] == p && !seen[c]) { seen[c] = 1; queue[tail++] = c }
      }
      print total }'
}
