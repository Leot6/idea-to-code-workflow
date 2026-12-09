#!/usr/bin/env bash
# panel.sh — how the workflow's terminal panels are drawn: each stage's
# monitor and `run.sh status`. Sourced, never run. A panel reads what other
# programs write and writes nothing. Four rules of layout hold for every one:
#   - 74 columns, never the terminal's width, so a frame is the same whoever
#     captures it; the one exception is a command that attaches to a session,
#     kept whole so it can be copied
#   - colour only on a terminal, and never under --no-color or NO_COLOR: a
#     status command pipes its frame
#   - durations and the clock in whole minutes, so a quiet panel draws the
#     same bytes look after look
#   - drawn again only when the frame changed, in place, never cleared and
#     filled again
# The callers run under LC_ALL=C: widths are counted on bytes here.
[ -n "${_RUNNER_PANEL_LOADED:-}" ] && return 0
_RUNNER_PANEL_LOADED=1
RUNNER_ROOT=${RUNNER_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}
. "$RUNNER_ROOT/lib/tmux.sh"
. "$RUNNER_ROOT/lib/machine.sh"

PANEL_WIDTH=74
PANEL_COLOR=0
# panel_color <1 to refuse colour>: colour only on a terminal
panel_color() { PANEL_COLOR=0; [ "${1:-0}" = 1 ] || [ -n "${NO_COLOR:-}" ] || [ ! -t 1 ] || PANEL_COLOR=1; }
paint() { if [ "$PANEL_COLOR" -eq 1 ]; then printf '\033[%sm%s\033[0m' "$1" "$2"; else printf '%s' "$2"; fi; }   # <code> <text>
# panel_args <argument>...: a stage panel's own, <topic> [--once] [--no-color]:
# sets ARG and ONCE and settles the colour; rc 1 on anything else
panel_args() {
  local a plain=0; ONCE=0; ARG=""
  for a; do case $a in --once) ONCE=1 ;; --no-color) plain=1 ;; -*) return 1 ;; *) [ -z "$ARG" ] || return 1; ARG=$a ;; esac; done
  [ -n "$ARG" ] && panel_color "$plain"
}
mark() { case $1 in done) paint 32 "$2✓" ;; now) paint 36 "$2▶" ;; red) paint 31 "$2✗" ;; none) paint 2 "$2–" ;; *) paint 2 "$2○" ;; esac; }   # <state> <name>

# dwidth <text> -> the columns it takes: an escape none, a character one
dwidth() {
  local s=$1 pre tail
  while [[ $s == *$'\033['* ]]; do pre=${s%%$'\033['*}; tail=${s#*$'\033['}; s=$pre${tail#*m}; done
  s=${s//[$'\x80'-$'\xbf']/}
  echo "${#s}"
}
# clip <n> <text> -> the text in n columns at most, cut with an ellipsis
clip() {
  [ "$(dwidth "$2")" -gt "$1" ] || { printf '%s' "$2"; return 0; }
  printf '%s' "$2" | LC_ALL=C awk -v n="$(($1 - 1))" 'BEGIN { RS = "\001" } {
    s = $0; o = ""; c = 0; i = 1; esc = 0
    while (i <= length(s)) {
      ch = substr(s, i, 1)
      if (ch == "\033" && match(substr(s, i), /^\033\[[0-9;]*m/)) { o = o substr(s, i, RLENGTH); i += RLENGTH; esc = 1; continue }
      if (ch ~ /[\200-\277]/) { o = o ch; i++; continue }
      if (c == n) break
      o = o ch; c++; i++
    }
    printf "%s\342\200\246%s", o, (esc ? "\033[0m" : "") }'
}
rtrim() { local s=$1; printf '%s' "${s%"${s##*[![:space:]]}"}"; }
# left: what a path or an id says first is what is cut when it is too long
clip_left() { # <n> <text>
  local s=$1 t=$2 w; w=$(dwidth "$t")
  [ "$w" -gt "$s" ] || { printf '%s' "$t"; return 0; }
  printf '\342\200\246%s' "$(printf '%s' "$t" | LC_ALL=C awk -v n="$((w - s + 1))" '{ s = $0; c = 0; i = 1
    while (i <= length(s) && (c < n || substr(s, i, 1) ~ /[\200-\277]/)) { if (substr(s, i, 1) !~ /[\200-\277]/) c++; i++ }
    printf "%s", substr(s, i) }')"
}
tilde() { local p=$1 h='~'; [ -z "${HOME:-}" ] || [ "$HOME" = / ] || p=${p/#"$HOME"/$h}; printf '%s' "$p"; }

PANEL_RULE=$(printf '%*s' "$PANEL_WIDTH" '' | tr ' ' '-')
rule() { paint 2 "$PANEL_RULE"; printf '\n'; }
# sep: a rule under a section only when the section drew a row, read from the
# caller's `drew`, so a section with nothing to show leaves no doubled rule
sep() { [ "${drew:-0}" -eq 1 ] || return 0; rule; drew=0; }
# row <label> <value>: one aligned label column, the eye reading down the values
row() { drew=1; clip "$PANEL_WIDTH" "$(rtrim "  $(paint 2 "$(printf '%-9s' "$1")") $2")"; printf '\n'; }
cont() { drew=1; clip "$PANEL_WIDTH" "$(rtrim "            $1")"; printf '\n'; }   # <value>: a row that goes on the one above
# lr <left> <right>: one line, the right part ending at the last column
lr() {
  local l=$1 r=$2 pad
  [ -n "$r" ] || { clip "$PANEL_WIDTH" "$l"; printf '\n'; return 0; }
  l=$(clip $((PANEL_WIDTH - $(dwidth "$r") - 1)) "$l")
  pad=$((PANEL_WIDTH - $(dwidth "$l") - $(dwidth "$r")))
  printf '%s%*s%s\n' "$l" "$pad" '' "$r"
}

# dur <seconds> -> 0m, 13m, 1h12m, 2d3h: whole minutes
dur() {
  local s=$1
  case $s in -*) s=0 ;; ''|*[!0-9]*) printf '?'; return 0 ;; esac
  if [ "$s" -lt 3600 ]; then printf '%dm' $((s / 60))
  elif [ "$s" -lt 86400 ]; then printf '%dh%02dm' $((s / 3600)) $(((s % 3600) / 60))
  else printf '%dd%dh' $((s / 86400)) $(((s % 86400) / 3600)); fi
}
# against <seconds> <limit>: a clock beside the limit that ends it when it is reached
against() { printf '%s of %s → %s left' "$(dur "$1")" "$(dur "$2")" "$(dur $(($2 > $1 ? $2 - $1 : 0)))"; }
at() { date -d "@$1" "+$2" 2>/dev/null || date -r "$1" "+$2" 2>/dev/null; }   # <epoch> <format>: local time, GNU or BSD date
when() { perl -MPOSIX -pe 's/\@(\d+)\@/strftime("%m-%d %H:%M", localtime($1))/ge'; }   # every @<epoch>@ in the text, as local time

# panel_head <title> <path> <live: 1 or 0> <now> [<state>]: the title, the
# time, the path; over them, for a program that reads one frame, the state
panel_head() {
  local live=""; [ "$3" != 1 ] || live="⟳2s · "
  [ -z "${5:-}" ] || [ "$3" = 1 ] || echo "state=$5"
  lr "$(paint 1 "$1")" "$(paint 2 "read-only · $live$(at "$4" '%m-%d %H:%M')")"
  printf '%s\n' "$(paint 2 "  $(clip_left $((PANEL_WIDTH - 2)) "$(tilde "$2")")")"
  rule
}

# recent <of what> <words for none>: the rows on its input, each moment
# written @<epoch>@, under their heading
recent() {
  local l n=0
  printf '%s  %s\n' "$(paint 2 recent)" "$(paint 2 "($1, last 8)")"
  while IFS= read -r l; do n=1; clip "$PANEL_WIDTH" "$(rtrim "$l")"; printf '\n'; done < <(when)
  [ "$n" -eq 1 ] || printf '  %s\n' "$(paint 2 "($2)")"
}
panel_foot() { rule; paint 2 "$1"; printf '\n'; }   # <what the panel reads and never does>

# --- sessions, as the runner records them ---------------------------------------

declare -A PSES=()
ses_read() { # <session dir>: PSES from its session.kv; rc 1 when there is none
  local line; PSES=()
  [ -f "$1/session.kv" ] || return 1
  while IFS= read -r line || [ -n "$line" ]; do [[ $line == *=* ]] && PSES[${line%%=*}]=${line#*=}; done < "$1/session.kv"
  return 0
}
ses_live() { ses_alive "${PSES[pane_pid]:-}" "${PSES[pane_start]:-x}" "${PSES[server_pid]:-}" "${PSES[server_start]:-x}"; }   # PSES's pane still runs
attach_cmd() { printf "tmux -S %s attach -r -t '=%s'" "${PSES[socket]:-?}" "${PSES[name]:-?}"; }   # read-only: looking, never typing
# ses_working: PSES is at a step, rather than kept between two or handed back
ses_working() { case ${PSES[state]:-} in starting|running|waiting) return 0 ;; esac; return 1; }

# sessions_block <active dir or ''> <dir>...: the live ones among them, a
# census and a read-only attach command for each; the active one first
sessions_block() {
  local active=$1 d short work=0 kept=0 first=1 mark tag w=0 tw=0 i; shift
  local -a dirs=() ids=() tags=() cmds=() marks=()
  for d in "$active" "$@"; do
    [ -n "$d" ] || continue
    case " ${dirs[*]} " in *" $d "*) continue ;; esac   # the active one comes first, and once
    ses_read "$d" || continue
    [ "${PSES[state]:-}" != ended ] && ses_live || continue
    dirs+=("$d"); short=$(basename "$d")
    if ses_working; then work=$((work + 1)); mark=" "; [ "$d" != "$active" ] || mark="▶"
    else kept=$((kept + 1)); mark=" "; fi
    tag="(${PSES[role]:-?})"
    ids+=("$short"); tags+=("$tag"); cmds+=("$(attach_cmd)"); marks+=("$mark")
    [ "${#short}" -le "$w" ] || w=${#short}; [ "${#tag}" -le "$tw" ] || tw=${#tag}
  done
  [ "${#dirs[@]}" -gt 0 ] || return 0
  ses_read "${dirs[0]}"
  row session "${PSES[role]:-?} · ${PSES[backend]:-?} · ${PSES[model]:-?}$(paint 36 " · $work working · $kept kept")"
  for i in "${!dirs[@]}"; do
    # attach lines are the one exception to the width: the command is copied whole
    if [ "$first" -eq 1 ]; then printf '  %s ' "$(paint 2 "$(printf '%-9s' attach)")"; first=0; else printf '            '; fi
    if [ "${#dirs[@]}" -eq 1 ]; then printf '%s\n' "${cmds[$i]}"
    else printf '%s %-*s %-*s %s\n' "${marks[$i]}" "$w" "${ids[$i]}" "$tw" "${tags[$i]}" "${cmds[$i]}"; fi
  done
}

# ses_clocks <session dir> <now> [line]: the rows for a session at a step: how
# long nothing has moved against the idle limit, and how long the step has run
# against the time limit, both the runner's own clocks. A step waiting out a
# quota limit or handed back has its clocks stopped. With `line`, the same on
# one line, for a panel that lists several sessions at a step.
ses_clocks() {
  local now=$2 q st held until
  ses_read "$1" || return 0
  st=${PSES[step_t]:-}; case $st in ''|*[!0-9]*) return 0 ;; esac
  q=${PSES[quiet_t]:-}; case $q in ''|*[!0-9]*) q=$now ;; esac
  held=${PSES[held_t]:-$now}
  case ${PSES[state]:-} in waiting) until=$(closed_until "${PSES[backend]:-}") && until=" until $(at "$until" '%H:%M')" || until="" ;; esac
  case ${PSES[state]:-}:${3:-} in
    running:|starting:)
      row idle "$(against $((now - q)) "$(cfg idle_limit)")"
      row step "$(against $((now - st)) "$(cfg time_limit)")" ;;
    running:line|starting:line)
      printf 'quiet %s of %s · step %s of %s' "$(dur $((now - q)))" "$(dur "$(cfg idle_limit)")" "$(dur $((now - st)))" "$(dur "$(cfg time_limit)")" ;;
    waiting:)
      row step "$(dur $((held - st))) of $(dur "$(cfg time_limit)"), stopped: waiting out a quota limit on ${PSES[backend]:-?}$until" ;;
    waiting:line)
      printf 'stopped: waiting out a quota limit%s' "$until" ;;
    held:)
      row step "$(dur $((held - st))) of $(dur "$(cfg time_limit)"), stopped: handed back $(dur $((now - held))) ago" ;;
    held:line)
      printf 'stopped: handed back %s ago' "$(dur $((now - held)))" ;;
  esac
}

# slots_in_use <backend> -> how many of its slots hold a running step
slots_in_use() {
  local g n=0
  for g in "$MACHINE_STATE/slots/$1"/*; do [ -e "$g" ] && _slot_held "$g" && n=$((n + 1)); done
  echo "$n"
}

# notify_row <topic's command or ''>: where a notice goes; the command itself
# may hold a secret address and is not shown
notify_row() {
  if [ -n "$1" ]; then row notify "the topic's command (topic.kv notify.cmd)"
  elif [ -n "$(cfg notify.cmd 2>/dev/null)" ]; then row notify "the machine's command (runner.kv notify.cmd)"
  else row notify "$(paint '1;33' none): a stop that needs a person reaches nobody"; fi
}

# fit_frame <frame>: the frame cut to the terminal's height. A frame drawn in
# place that is taller than the terminal scrolls its top away on every
# redraw, so the lines past the height become one line that counts them.
fit_frame() {
  local rows n
  rows=$(stty size < /dev/tty 2>/dev/null)
  rows=${rows%% *}
  # no terminal to ask, or one too small to cut for: the frame is drawn whole
  [ "${rows:-0}" -gt 3 ] 2>/dev/null || rows=1000
  n=$(grep -c '' <<< "$1")
  if [ "$n" -lt "$rows" ]; then
    printf '%s\n' "$1"
  else
    head -n $((rows - 2)) <<< "$1"
    echo "… $((n - rows + 2)) lines more below: a taller terminal shows them"
  fi
}

# panel_loop <render function> <once: 1 or 0> [<refresh function>]: one
# frame, or a frame every two seconds, drawn only when it changed: in place on
# a terminal, appended when piped. The refresh function runs before each frame
# in the panel's own shell, so what it reads lasts from one frame to the next.
panel_loop() {
  local frame last="" l
  if [ "$2" = 1 ]; then [ -z "${3:-}" ] || "$3"; "$1"; return 0; fi
  [ "$PANEL_COLOR" -eq 0 ] || printf '\033[2J\033[H'
  while :; do
    [ -z "${3:-}" ] || "$3"
    frame=$("$1")
    if [ "$frame" != "$last" ]; then
      if [ "$PANEL_COLOR" -eq 1 ]; then
        printf '\033[H'
        fit_frame "$frame" | while IFS= read -r l; do printf '%s\033[K\n' "$l"; done
        printf '\033[J'
      else printf '%s\n' "$frame"; fi
      last=$frame
    fi
    sleep 2
  done
}
