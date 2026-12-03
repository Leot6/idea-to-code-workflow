#!/usr/bin/env bash
# monitor.sh — where a topic's delivery stands, as a terminal panel
# (protocol.md, "Watching a run").
#
#   monitor.sh <topic> [--once] [--no-color]
#
# Without --once the panel is drawn every 2 seconds, again only when it
# changed.
set -uo pipefail
export LC_ALL=C
PROG=monitor
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib.sh"
. "$WF_ROOT/runner/lib/panel.sh"

usage="usage: monitor.sh <topic> [--once] [--no-color]"
ONCE=0; NOCOLOR=0; ARG=""
for a in "$@"; do
  case $a in --once) ONCE=1 ;; --no-color) NOCOLOR=1 ;; -*) die "$usage" ;; *) [ -z "$ARG" ] || die "$usage"; ARG=$a ;; esac
done
[ -n "$ARG" ] || die "$usage"
TOPIC=$(topic_dir "$ARG") || exit 2
D="$TOPIC/delivery"; NAME=$(basename "$TOPIC")
panel_color "$NOCOLOR"

# cmd <room> <command> [<more>]: what the owner runs next, with the topic's
# path when it fits the room it has on its row
cmd() { local c="launch.sh $2 $(tilde "$TOPIC")${3:+ $3}"; [ "$(dwidth "$c")" -le "$1" ] || c="launch.sh $2 <topic>${3:+ $3}"; printf '%s' "$c"; }
declare -A PARK=()
read_park() { local line; PARK=(); [ -f "$D/park" ] || return 0; while IFS= read -r line; do [[ $line == *=* ]] && PARK[${line%%=*}]=${line#*=}; done < "$D/park"; }

doing() { # <input kind> -> what a step of that kind does
  case $1 in
    implement) echo implementing ;; repair) echo "repairing what the checks found" ;; fix) echo "fixing the review's findings" ;;
    ruled) echo "going on with the ruling" ;; count) echo "asked about its commits" ;; review) echo reviewing ;;
    amended) echo "bringing its commits in line with the amended plan" ;; final) echo "repairing the final gates" ;;
    rereview) echo "reviewing the fix" ;; rebase) echo "rebasing onto the target" ;; rebase-review) echo "reviewing the rebase" ;;
    rebase-rereview) echo "reviewing the fix of the rebase" ;; *) echo "${1:-at work}" ;;
  esac
}
mark() { case $1 in done) paint 32 "$2✓" ;; now) paint 36 "$2▶" ;; red) paint 31 "$2✗" ;; none) paint 2 "$2–" ;; *) paint 2 "$2○" ;; esac; }   # <state> <name>

load() {
  KV=(); KV_ORDER=()
  if [ -f "$D/topic.kv" ]; then kv_load "$D/topic.kv"; elif [ -f "$TOPIC/topic.kv" ]; then kv_load "$TOPIC/topic.kv"; fi
  CO=${KV[checkout]:-}; [ -n "$CO" ] || [ -z "${KV[repo]:-}" ] || CO="${KV[repo]}-$NAME"
  LED=$(complete "$D/ledger.tsv" 2>/dev/null); fold_load; LAST=${F[last]}
  read_park; PARKED=""; [ "${PARK[resolved]:-1}" != 0 ] || PARKED=${PARK[reason]:-?}
  ALIVE=""; ! supervised "$TOPIC" || ALIVE=1
  OPEN=${F[open]}
  ACTIVE=""; [ -z "$OPEN" ] || ACTIVE="$D/sessions/$(field "$OPEN" dir)"
  ACTIVE_STATE=""; [ -z "$ACTIVE" ] || ! ses_read "$ACTIVE" || ACTIVE_STATE=${PSES[state]:-}
  ORDER=(); [ ! -f "$TOPIC/plan/order" ] || mapfile -t ORDER < <(grep -v '^[[:space:]]*$' "$TOPIC/plan/order")
  DONE=" ${F[done]} "
  CUR=${F[next]}
}

headline() {
  local age="" t
  t=${PARK[t]:-}; case $t in ''|*[!0-9]*) ;; *) age="$(dur $((NOW - t))) ago" ;; esac
  case $ST in
    PARKED)
      lr "$(paint '1;33' '⏸ PARKED — needs you')" "$(paint 2 "$age")"
      row reason "${PARK[reason]:-?} · slice ${PARK[slice]:--} · ${PARK[step]:--}"
      park_detail
      if needs_ruling "${PARK[reason]:-}"; then row next "$(cmd 62 rule "--text '…'")"; cont "then $(cmd 57 launch)"
      else case ${PARK[reason]:-} in
        plan_amend) row next "planning amends the plan and it converges again"; cont "then $(cmd 57 launch)" ;;
        workflow_changed) row next "$(cmd 62 launch --adopt)" ;;
        *) row next "put its cause right"; cont "then $(cmd 57 launch)" ;;
      esac; fi ;;
    LANDED)
      t="$(cut -f1 <<< "${F[landed]}") $(field "${F[landed]}" target)"
      lr "$(paint '1;32' "✓ LANDED on ${KV[target]:-the target}")" "$(paint 2 "$(dur $((NOW - ${t%% *}))) ago")"
      t=${t#* }; row landed "${KV[target]:-?} at ${t:0:12}"
      t=$(field "$(awk -F'\t' '$2 == "cleanup"' <<< "$LED" | tail -1)" kept)
      [ -z "$t" ] || row kept "git kept $t: it holds what was not merged or committed"
      row next "pushing it is the owner's" ;;
    AWAITING_APPROVAL)
      lr "$(paint '1;32' '✓ READY TO LAND — needs your approval')" "$(paint 2 "$(dur $((NOW - $(cut -f1 <<< "$LAST")))) ago")"
      [ "$(field "$LAST" moved)" != yes ] || row note "the target kept moving while it landed: approve it once it rests"
      [ "$(field "$LAST" realigned)" != yes ] || row note "it was rebased again before landing: read what changed"
      [ "$(field "$LAST" remote)" != unread ] || row note "the target's upstream could not be read"
      row next "$(cmd 62 status --land)"
      cont "then $(cmd 57 land)" ;;
    LIMIT_WAIT)
      ses_read "$ACTIVE"; t=$(closed_until "${PSES[backend]:-}") && t=" until $(at "$t" '%H:%M')" || t=""
      printf '%s\n' "$(paint '1;36' '⏳ WAITING')$(paint 2 " — a quota limit on ${PSES[backend]:-its backend}$t; the step goes on then")" ;;
    RUNNING)
      if [ -n "$OPEN" ]; then t="$( [ "$(cut -f3 <<< "$OPEN")" = land ] && echo landing || echo "slice $(cut -f3 <<< "$OPEN")") · $(doing "$(field "$OPEN" input)")"
      elif [ "$CUR" = land ]; then t=landing; else t="slice $CUR"; fi
      printf '%s\n' "$(paint '1;32' '▶ RUNNING')$(paint 2 " — $t")" ;;
    BROKEN)
      printf '%s\n' "$(paint '1;31' '✗ STOPPED — the conductor crashed and was not started again')"
      row next "read delivery/supervisor.log"; cont "then $(cmd 57 launch)" ;;
    BETWEEN_STEPS)
      printf '%s\n' "$(paint '1;33' '○ NOTHING RUNS')$(paint 2 " — the run stopped between two steps")"
      row next "$(cmd 62 launch)" ;;
    *)
      printf '%s\n' "$(paint 2 '○ NOT STARTED')"
      row next "$(cmd 62 launch)" ;;
  esac
}

# the park's detail, two rows at most with a pointer to the rest; the screen
# it left, its last lines; a notice that did not go out
park_detail() {
  local d=${PARK[detail]:-} w=$((PANEL_WIDTH - 12)) first rest line n=0
  if [ "$(dwidth "$d")" -le "$((2 * w))" ]; then
    first=$(printf '%s' "$d" | fold -s -w "$w" | head -1); rest=${d#"$first"}; rest=${rest# }
    row detail "$first"; [ -z "$rest" ] || cont "$rest"
  else
    row detail "$(clip "$w" "$d")"
    cont "$(paint 2 "▸ in full: $(cmd 51 status --park)")"
  fi
  if [ -s "$D/park.screen" ]; then
    while IFS= read -r line; do
      line=$(rtrim "$line"); [ -n "$line" ] || continue
      if [ "$n" -eq 0 ]; then row screen "| $line"; else cont "| $line"; fi; n=$((n + 1))
    done < <(grep -v '^[[:space:]]*$' "$D/park.screen" | tail -6)
  fi
  [ "${PARK[notified]:-1}" != 0 ] || row notice "$(paint '1;33' 'not sent'): the next launch sends it"
}

# the slices, each with its mark, wrapped at the panel's width; then the steps
# of the slice under way, or of the landing
geography() {
  local s m line="" segs=() n=0 a=0 p=0 i
  [ "${#ORDER[@]}" -gt 0 ] || return 0
  for s in "${ORDER[@]}"; do
    case $DONE in *" $s "*) segs+=("$(mark done "$s")"); n=$((n + 1)); continue ;; esac
    if [ "$s" = "$CUR" ] && [ -n "$LED" ]; then segs+=("$(mark now "$s")"); a=$((a + 1)); else segs+=("$(mark todo "$s")"); p=$((p + 1)); fi
  done
  segs+=("$(paint 2 "($n done · $a under way · $p to do)")")
  i=0
  for s in "${segs[@]}"; do
    if [ -n "$line" ] && [ $(( $(dwidth "$line") + 1 + $(dwidth "$s") )) -gt $((PANEL_WIDTH - 12)) ]; then
      if [ "$i" -eq 0 ]; then row slices "$line"; else cont "$line"; fi; i=1; line=""
    fi
    line+="${line:+ }$s"
  done
  if [ "$i" -eq 0 ]; then row slices "$line"; else cont "$line"; fi
  [ -n "$LED" ] || return 0
  if [ "$CUR" = land ]; then landing_bar; else steps_bar "$CUR"; fi
}

steps_bar() { # <slice>
  local s=$1 oi="" orole="" facts impl nrev verdict nfix made="" planned base im gm rm fm
  if [ -n "$OPEN" ] && [ "$(cut -f3 <<< "$OPEN")" = "$s" ]; then oi=$(field "$OPEN" input); orole=$(field "$OPEN" role); fi
  facts=$(awk -F'\t' -v s="$s" -v a="${F[gen]}" 'NR > a && $3 == s { o = ""; r = ""; v = ""
      for (i = 6; i <= NF; i++) { if ($i ~ /^outcome=/) o = substr($i, 9); if ($i ~ /^role=/) r = substr($i, 6); if ($i ~ /^verdict=/) v = substr($i, 9) }
      if ($2 == "session" && r == "implementer" && o == "done") impl = 1
      if ($2 == "review") { nrev++; verdict = v }
      if ($2 == "fix") nfix++ }
    END { print impl + 0, nrev + 0, nfix + 0, (verdict == "" ? "-" : verdict) }' <<< "$LED")
  read -r impl nrev nfix verdict <<< "$facts"
  im=todo; case $oi in implement|ruled|count|amended) im=now ;; *) [ "$impl" = 0 ] || im=done ;; esac
  gm=todo; if [ "$oi" = repair ]; then gm=now; elif [ "$nrev" -gt 0 ] || [ "$orole" = reviewer ]; then gm=done; elif [ "$impl" = 1 ] && [ -z "$oi" ] && [ -n "$ALIVE" ]; then gm=now; fi
  rm=todo; if [ "$orole" = reviewer ]; then rm=now; elif [ "$verdict" = conforms ]; then rm=done; fi
  fm=todo; if [ "$oi" = fix ]; then fm=now; elif [ "$nfix" -gt 0 ]; then fm=done; elif [ "$verdict" = conforms ]; then fm=none; fi
  base=${F[tip]}
  [ -z "$base" ] || [ ! -d "$CO" ] || made=$(git -C "$CO" rev-list --count "$base..HEAD" 2>/dev/null)
  planned=$(hdr "$TOPIC/plan/slices/$s.md" commit 2>/dev/null | grep -c .)
  row steps "$(mark "$im" implement) $(mark "$gm" gates) $(mark "$rm" review) $(mark "$fm" fix)$(paint 2 " · reviews $nrev · commits ${made:-?} of $planned")"
}

landing_bar() {
  local am fm pm lm
  am=todo; if [ -n "${F[rebase]}" ]; then am=now; elif [ -n "${F[final]}" ] || [ "$(cut -f2 <<< "${F[last]}")" = rebase_end ]; then am=done; fi
  fm=todo; case ${F[final]%% *} in green) fm=done ;; red) fm=red ;; esac
  pm=todo; if [ -n "${F[landed]}" ] || [ -f "$D/approved" ]; then pm=done; elif [ "$ST" = AWAITING_APPROVAL ]; then pm=now; fi
  lm=todo; [ -z "${F[landed]}" ] || lm=done
  row landing "$(mark "$am" align) $(mark "$fm" final) $(mark "$pm" approval) $(mark "$lm" landed)"
}

clocks() {
  local t s n line now_slice
  if [ -n "$ACTIVE" ]; then
    ses_read "$ACTIVE"
    if [ "${PSES[state]:-}" = starting ] && [ -n "${PSES[backend]:-}" ]; then
      row slot "waiting in line: $(slots_in_use "${PSES[backend]}") of $(slot_limit "${PSES[backend]}") on ${PSES[backend]} in use"
    else ses_clocks "$ACTIVE" "$NOW"; fi
    t=$(field "$OPEN" attempt)
    [ -z "$t" ] || row attempt "$t of $ATTEMPTS → $((ATTEMPTS - t > 0 ? ATTEMPTS - t : 0)) left"
  fi
  if [ "$CUR" != land ] && [ -n "$LED" ]; then
    n=${F[repairs]}
    [ "$n" -eq 0 ] || row repairs "$n of $FIXES → $((FIXES - n > 0 ? FIXES - n : 0)) left"
  fi
  [ -n "$LED" ] || return 0
  t=$(tally "$TOPIC" "$(clock_end "$TOPIC" "$NOW")")
  now_slice=$CUR
  line=$(awk -F'\t' -v g="$now_slice" '$1 == g' <<< "$t")
  [ -z "$line" ] || row "$( [ "$now_slice" = land ] && echo landing || echo slice)" "$(worked "$line")"
  line=$(awk -F'\t' 'NR == 1 { from = $2 } { if ($3 > to) to = $3; for (i = 5; i <= 7; i++) down[i] += $i } END { printf "total\t%d\t%d\t0\t%d\t%d\t%d\t0\t0\t0\t0\t0\t0\t%d\n", from, to, down[5], down[6], down[7], to - from }' <<< "$t")
  row topic "$(worked "$line"), since $(at "$(cut -f2 <<< "$line")" '%m-%d %H:%M')"
}
worked() { # <tally line> -> "work …, down …": both clocks, named
  local parked quota approval ran down
  IFS=$'\t' read -r _ _ _ _ parked quota approval _ _ _ _ _ _ ran <<< "$1"
  down=$((parked + quota + approval))
  printf 'work %s · down %s' "$(dur $((ran - down)))" "$(dur "$down")"
}

recent() {
  local line
  printf '%s  %s\n' "$(paint 2 recent)" "$(paint 2 '(ledger, last 8)')"
  [ -n "$LED" ] || { printf '  %s\n' "$(paint 2 '(nothing yet)')"; return 0; }
  tail -8 <<< "$LED" | awk -F'\t' '{ r = ""; for (i = 6; i <= NF; i++) r = r (r == "" ? "" : " ") $i
      if ($1 ~ /^[0-9]+$/) printf "  @%s@  %-14s %-6s %s\n", $1, $2, $3, r; else print "  " $0 }' | when \
    | while IFS= read -r line; do clip "$PANEL_WIDTH" "$(rtrim "$line")"; printf '\n'; done
}

render() {
  local drew=0 reason=""
  NOW=$(date +%s); load
  # the one state that wants the owner's eyes, read once for the headline and
  # for the line a program reads
  if [ -n "$PARKED" ]; then ST=PARKED; reason=$PARKED
  elif [ -n "${F[landed]}" ]; then ST=LANDED
  elif [ -n "$ALIVE" ]; then ST=RUNNING; [ "$ACTIVE_STATE" != waiting ] || ST=LIMIT_WAIT
  elif [ -n "${F[awaiting]}" ] && [ ! -f "$D/approved" ]; then ST=AWAITING_APPROVAL
  elif [ "$(kvf "$D/supervisor" stopped)" = crashes ]; then ST=BROKEN
  elif [ -n "$LED" ]; then ST=BETWEEN_STEPS
  else ST=NOT_STARTED; fi
  [ "$ONCE" -eq 0 ] || echo "state=$ST${reason:+ reason=$reason}"
  panel_head "delivery · $NAME" "$TOPIC" "$((1 - ONCE))" "$NOW"
  headline; drew=1
  if [ -n "${KV[repo]:-}" ]; then
    row repo "$(clip_left 62 "$(tilde "${KV[repo]}")")"
    row branch "${KV[branch]:-?} → ${KV[target]:-?}"
    row checkout "$(clip_left 62 "$(tilde "$CO")")"
  fi
  sep; geography; sep
  sessions_block "$ACTIVE" "$D"/sessions/*; sep
  clocks; sep
  recent; rule
  if [ -n "$ALIVE" ] && [ -n "$PARKED" ]; then row supervise "$(paint '1;33' repeating) the park's notice, $(kvf "$D/supervisor" repeats) sent; launch.sh ack holds one"
  elif [ -n "$ALIVE" ]; then row supervise "$(paint 32 running) (pid $(kvf "$D/supervisor" pid)), since $(at "$(kvf "$D/supervisor" t)" '%m-%d %H:%M')"
  elif [ "$ST" = BROKEN ]; then row supervise "$(paint '1;31' stopped) after $(kvf "$D/supervisor" crashes) crashes"
  else row supervise "not running"; fi
  notify_row "${KV[notify.cmd]:-}"
  rule
  paint 2 "reads the topic only · writes nothing · its commands are launch.sh's"; printf '\n'
}

panel_loop render "$ONCE"
