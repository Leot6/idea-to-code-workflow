#!/usr/bin/env bash
# launch.sh — the owner's commands for a topic's delivery (protocol.md).
#
#   launch.sh launch <topic> [--adopt] [--in-place]   start, or start again after a park
#   launch.sh stop <topic>                            park at the next step; repeat notices stop
#   launch.sh rule <topic> [--topic] [--accept] [--pilot] --text <words> | --file <file>
#   launch.sh amend <topic> --text <words> | --file <file>
#   launch.sh redo <topic> --from <slice> --text <words> | --file <file>
#   launch.sh ack <topic>                             someone is on it: pause the repeat notices once
#   launch.sh land <topic>                            approve the landing
#   launch.sh status <topic> [--slices | --rounds | --park | --land | --roles]
#   launch.sh wait <topic>                            back when someone is needed or a slice is done
#
# Exit: 0 done · 1 refused, with the reason · 2 usage.
set -uo pipefail
export LC_ALL=C
PROG=launch
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib.sh"
. "$WF_ROOT/runner/lib/panel.sh"
RUN="$WF_ROOT/runner/run.sh"
refuse() { echo "$PROG: $*" >&2; exit 1; }

usage="usage: launch.sh launch|stop|rule|amend|redo|ack|land|status|wait <topic> ..."
[ $# -ge 2 ] || die "$usage"
CMD=$1; TOPIC=$(topic_dir "$2") || exit 2; shift 2
D="$TOPIC/delivery"; P="$D/park"

alive() { supervised "$TOPIC"; }
parked() { [ -f "$P" ] && [ "$(kvf "$P" resolved)" = 0 ]; }
signed() { local out; out=$(bash "$WF_ROOT/contract/plan_check.sh" converged "$TOPIC" 2>&1) || refuse "the plan is not the one the owner signed (plan.converged):"$'\n'"$out"; }

start_checks() { # [<1: plan.amend stands for a cause outside the topic, ruled on>]
  local out co br extra k
  for t in git tmux perl; do command -v "$t" > /dev/null || refuse "$t is not installed"; done
  out=$(bash "$WF_ROOT/contract/plan_check.sh" topic "$TOPIC" delivery 2>&1) || refuse "topic.kv is not valid for delivery:"$'\n'"$out"
  signed
  [ ! -f "$TOPIC/plan.amend" ] || [ -n "${1:-}" ] || refuse "plan.amend is waiting for planning: amend the plan and converge it again first"
  kv_load "$TOPIC/topic.kv"
  # each backend a role runs on, a slice's own included, can start a session here
  for k in "${KV_ORDER[@]}"; do
    case $k in implementer.backend|reviewer.backend|slice.*.backend)
      out=$(bash "$RUN" ready "${KV[$k]}" 2>&1) || refuse "${k%.backend} cannot start a session on this machine: ${out#run: }" ;;
    esac
  done
  co=${KV[checkout]:-${KV[repo]}-$(basename "$TOPIC")}
  if [ -e "$co" ]; then
    br=$(git -C "$co" symbolic-ref -q --short HEAD 2>/dev/null) || refuse "$co exists and is not a checkout of a branch"
    [ "$(common_dir "$co")" = "$(common_dir "${KV[repo]}")" ] && [ "$br" = "${KV[branch]}" ] \
      || refuse "$co exists and is not this repository's checkout of ${KV[branch]}"
  fi
  if git -C "${KV[repo]}" rev-parse -q --verify "refs/heads/${KV[branch]}" > /dev/null; then
    extra=$(git -C "${KV[repo]}" rev-list --count "${KV[target]}..${KV[branch]}")
    [ "$extra" -eq 0 ] || { fold_load; [ -n "${F[last]}" ]; } \
      || refuse "branch ${KV[branch]} holds $extra commit(s) the target does not; they did not pass this run's gates and review"
  fi
}

roles_of() { # <kv file> <source label>: each role's backend, model and effort, plus slice overrides and same-model warnings
  local src=$2 r k s ib im rb rm; local -a ov=() sm=()
  kv_load "$1"
  for r in implementer reviewer; do
    echo "$PROG: $r: $(role_kv - "$r" backend) $(role_kv - "$r" model) $(role_kv - "$r" effort) ($src)"
    ov=()
    for k in "${KV_ORDER[@]}"; do
      case $k in slice.*."$r".backend|slice.*."$r".model|slice.*."$r".effort)
        s=${k#slice.}; s=${s%%.*}
        case " ${ov[*]} " in *" $s "*) ;; *) ov+=("$s") ;; esac
        case $k in *.effort) ;; *) case " ${sm[*]} " in *" $s "*) ;; *) sm+=("$s") ;; esac ;; esac ;;
      esac
    done
    for s in "${ov[@]}"; do echo "$PROG:   slice $s: $(role_kv "$s" "$r" backend) $(role_kv "$s" "$r" model) $(role_kv "$s" "$r" effort)"; done
  done
  [ "$(role_kv - implementer backend)/$(role_kv - implementer model)" != "$(role_kv - reviewer backend)/$(role_kv - reviewer model)" ] \
    || echo "$PROG: the reviewer runs on the implementer's own backend and model; each review shares its blind spots"
  for s in "${sm[@]}"; do
    ib=$(role_kv "$s" implementer backend); im=$(role_kv "$s" implementer model)
    rb=$(role_kv "$s" reviewer backend); rm=$(role_kv "$s" reviewer model)
    [ "$ib/$im" != "$rb/$rm" ] || echo "$PROG: slice $s: reviewer shares the implementer's backend and model ($ib $im)"
  done
}
roles_status() { # status --roles: read-only preview of running vs next launch and live session match
  local d s b m e nb nm ne
  if [ -f "$D/topic.kv" ]; then
    roles_of "$D/topic.kv" "delivery/topic.kv, running"
    if [ -f "$TOPIC/topic.kv" ] && ! cmp -s "$D/topic.kv" "$TOPIC/topic.kv"; then
      echo "$PROG: next launch differs:"
      roles_of "$TOPIC/topic.kv" "topic.kv, next launch"
    fi
  elif [ -f "$TOPIC/topic.kv" ]; then roles_of "$TOPIC/topic.kv" "topic.kv, next launch"
  else refuse "no topic.kv in $TOPIC"; fi
  [ -f "$TOPIC/topic.kv" ] && kv_load "$TOPIC/topic.kv"
  for d in "$D"/sessions/*; do
    ses_read "$d" && [ "${PSES[state]:-}" != ended ] && ses_live || continue
    s=$(basename "$d"); s=${s%-*-*}; b=${PSES[backend]:-}; m=${PSES[model]:-}; e=${PSES[effort]:-}
    nb=$(role_kv "$s" "${PSES[role]:-}" backend); nm=$(role_kv "$s" "${PSES[role]:-}" model); ne=$(role_kv "$s" "${PSES[role]:-}" effort)
    [ "$b/$m/$e" = "$nb/$nm/$ne" ] || echo "$PROG: live session $(basename "$d") (${PSES[state]}): $b $m $e; next launch configures $nb $nm $ne (replaced on next step)"
  done
}

checkout() { # the topic's checkout of its branch, made the first time
  local co=${KV[checkout]:-${KV[repo]}-$(basename "$TOPIC")}
  [ ! -e "$co" ] || return 0
  if git -C "${KV[repo]}" rev-parse -q --verify "refs/heads/${KV[branch]}" > /dev/null; then
    echo "$PROG: checking out ${KV[branch]} at $co"
    git -C "${KV[repo]}" worktree add -q "$co" "${KV[branch]}" || refuse "cannot check out ${KV[branch]} at $co"
  else
    echo "$PROG: making branch ${KV[branch]} from ${KV[target]} ($(git -C "${KV[repo]}" rev-parse --short "${KV[target]}")), checked out at $co"
    git -C "${KV[repo]}" worktree add -q -b "${KV[branch]}" "$co" "${KV[target]}" || refuse "cannot make $co"
  fi
}

# the workflow version this topic runs: the topic's own checkout of the
# workflow (contract/workflow.sh), at the commit it was made or adopted at
workflow() { # <adopt: 1 or empty> -> the directory to run from; cmd_launch checked what refuses it
  local wt
  wt=$(bash "$WF_ROOT/contract/workflow.sh" "$TOPIC" ${1:+--adopt}) || exit 1
  printf 'path=%s\ncommit=%s\n' "$wt" "$(git -C "$wt" rev-parse HEAD)" > "$D/workflow"
  echo "$wt"
}
tmux_sessions() { local d; for d in "$D"/sessions/*; do ses_read "$d" && [ "${PSES[state]:-}" != ended ] && ses_live && echo "${PSES[name]}"; done; }   # this topic's live sessions

cmd_launch() {
  local adopt="" inplace="" a root f="" outside="" out park_bak="" amend_bak="" rc
  for a in "$@"; do case $a in --adopt) adopt=1 ;; --in-place) inplace=1 ;; *) die "$usage" ;; esac; done
  ! alive || parked || refuse "a supervisor already runs this topic (pid $(kvf "$D/supervisor" pid)): launch.sh status $TOPIC"
  # a final gate red for a cause outside the topic: once the owner put it right
  # and ruled, the plan is not handed back, and the landing starts again
  if parked && [ "$(kvf "$P" reason)" = plan_amend ] && [ "$(hdr "$TOPIC/plan.amend" cause 2>/dev/null | sed -n 1p)" = final_gate ] \
     && ruling_for "$(kvf "$P" id)" > /dev/null; then outside=1; fi
  # every refusal comes before anything changes: a refused launch leaves the
  # park as it was, its repeated notice too
  start_checks "$outside"
  if parked && needs_ruling "$(kvf "$P" reason)" && [ ! -e "$D/amend" ] && [ ! -e "$D/redo" ]; then   # handed back or done again: no ruling
    if review_limit "$(kvf "$P" reason)" "$(kvf "$P" step)"; then
      f=$(ruling_for "$(kvf "$P" id)") && [ "$(hdr "$f" accept | sed -n 1p)" = yes ] \
        || refuse "still parked ($(kvf "$P" reason), last review $MAX_REVIEWS of $MAX_REVIEWS): $(kvf "$P" detail)"$'\n'"answer with: launch.sh rule $TOPIC --accept --text '...', launch.sh amend $TOPIC --text '...', or launch.sh redo $TOPIC --from <slice> --text '...'"
    else
      f=$(ruling_for "$(kvf "$P" id)") || refuse "still parked ($(kvf "$P" reason)): $(kvf "$P" detail)"$'\n'"answer it first: launch.sh rule $TOPIC --text '...'"
    fi
  fi
  if [ -z "$inplace" ]; then
    git -C "$WF_ROOT" rev-parse -q --verify HEAD > /dev/null || refuse "the workflow is not a git checkout; launch it with --in-place"
    bash "$WF_ROOT/contract/workflow.sh" "$TOPIC" --check ${adopt:+--adopt} > /dev/null || exit 1
    [ -z "$adopt" ] || [ -z "$(tmux_sessions)" ] || refuse "sessions of this topic are still alive and run hooks from $(kvf "$D/workflow" path): launch without --adopt to let them finish and stop the topic then, or end them with $(kvf "$D/workflow" path)/runner/run.sh stop (that step is then failed and done again)"
  fi
  stop_supervisor 1   # one that only repeats a park's notice gives way
  [ -z "$outside" ] || { amend_bak=$(cat "$TOPIC/plan.amend"); rm -f "$TOPIC/plan.amend"; echo "$PROG: the cause was outside the topic: the landing starts again from aligning with the target"; }
  mkdir -p "$D/rulings" || refuse "cannot write $D"
  if parked; then
    if [ "$(kvf "$P" notified)" != 1 ]; then notice page "park.$(kvf "$P" reason)" "$(basename "$TOPIC") parked: $(kvf "$P" detail)" || true; fi
    [ -z "$f" ] || echo "$PROG: resuming with the ruling $f"
    park_bak=$(cat "$P")
    sed 's/^resolved=0$/resolved=1/' "$P" > "$P.tmp" && mv "$P.tmp" "$P"
  fi
  roles_of "$TOPIC/topic.kv" "topic.kv"
  # the notice a park sends, tried once; when nothing takes it, the reason the
  # notification command gave is said with where to set one
  out=$(bash "$RUN" notify info test "$(basename "$TOPIC"): delivery is starting; this is the notice a park sends" ${KV[notify.cmd]:+--notify "${KV[notify.cmd]}"} 2>&1) \
    || { echo "$PROG: no notification command took the test notice: parks will reach nobody. runner/README.md, \"Machine configuration\", says how to set one"
         grep -v '^run: ' <<< "$out"; } >&2
  cp "$TOPIC/topic.kv" "$D/topic.kv" || refuse "cannot write $D/topic.kv"
  checkout
  if [ -n "$inplace" ]; then root=$WF_ROOT; printf 'path=%s\ncommit=in-place\n' "$root" > "$D/workflow"; else root=$(workflow "$adopt") || exit 1; fi
  rm -f "$D/stop"
  supervise "$root"; rc=$?
  if [ "$rc" -eq 1 ]; then
    [ -z "$park_bak" ] || { printf '%s\n' "$park_bak" > "$P.tmp.$$" && mv "$P.tmp.$$" "$P"; }
    [ -z "$amend_bak" ] || { printf '%s\n' "$amend_bak" > "$TOPIC/plan.amend.tmp.$$" && mv "$TOPIC/plan.amend.tmp.$$" "$TOPIC/plan.amend"; }
    refuse "the supervisor exited before starting the conductor (see $D/supervisor.log); the previous state was restored"
  elif [ "$rc" -ne 0 ]; then
    refuse "could not confirm that the supervisor took over; inspect launch.sh status $TOPIC, $D/supervisor.log and $D/ledger.tsv before launching again"
  fi
  echo "$PROG: started; watch it live in a terminal of your own: bash $root/delivery-workflow/monitor.sh $TOPIC"
}

cmd_stop() {
  if alive && parked; then stop_supervisor; echo "$PROG: the repeat notices of this park are stopped; the park stands"; return 0; fi
  if alive; then
    : > "$D/stop"; echo "$PROG: the topic parks at its next step"
    [ -z "$(tmux_sessions)" ] || echo "$PROG: a session is working and is not stopped: it finishes its step, and the next launch takes up what it did"
    return 0
  fi
  echo "$PROG: nothing runs for this topic; there is nothing to stop"
}

cmd_rule() {
  local scope="" text="" n slice f to refusal="" accept="" pilot=""
  while [ $# -gt 0 ]; do
    case $1 in --topic) scope=topic; shift ;; --accept) accept=1; shift ;; --pilot) pilot=1; shift ;; --text) [ $# -ge 2 ] || die "$usage"; text=$2; shift 2 ;; --file) [ $# -ge 2 ] || die "$usage"; text=$(cat "$2") || refuse "cannot read $2"; shift 2 ;; *) die "$usage" ;; esac
  done
  [ -n "$text" ] || die "$usage"
  [ -z "$accept" ] || { parked && case $(kvf "$P" reason) in review_findings|rebase_findings|land_conflict) ;; *) false ;; esac; } \
    || refuse "--accept accepts what a review park still finds, or a rebase as its session left it: the topic is not parked for that"
  [ -n "$accept" ] || ! parked || ! review_limit "$(kvf "$P" reason)" "$(kvf "$P" step)" \
    || refuse "review $MAX_REVIEWS of $MAX_REVIEWS still blocks: no further fix; use --accept to accept as is, amend to change the plan, or redo to do it again"
  if parked; then
    to=$(kvf "$P" id); slice=$(kvf "$P" slice); [ "$slice" != - ] || slice=topic; [ -z "$scope" ] || slice=topic
    [ "$(kvf "$P" step)" != land ] || slice=land
  elif fold_load && [ -n "${F[awaiting]}" ] && ! alive; then
    # the owner does not approve the landing: what he rules is what the plan must change
    refusal=1; to="approval.${F[awaiting]}"; slice=land; scope=""
  else refuse "the topic is neither parked nor waiting for approval: a ruling answers a park, or refuses the approval"
  fi
  mkdir -p "$D/rulings"
  n=1; for f in "$D/rulings/$slice".*.md; do [ -e "$f" ] || continue; f=${f%.md}; f=${f##*.}; [ "$f" -lt "$n" ] || n=$((f + 1)); done
  [ -n "$scope" ] || { [ "$slice" != topic ] || scope=topic; }
  while f=$(ruling_for "$to"); do rm "$f" || refuse "cannot replace $f"; echo "$PROG: this ruling replaces the one given on the same park before, $f"; done   # a park has one ruling
  { printf 'park: %s\nscope: %s\n' "$to" "${scope:-slice}"; [ -z "$accept" ] || printf 'accept: yes\n'; [ -z "$pilot" ] || printf 'by: pilot\n'
    printf '\n%s\n' "$text"; } > "$D/rulings/$slice.$n.md" \
    || refuse "cannot write the ruling"
  if [ -n "$refusal" ]; then
    supervise || refuse "ruling $D/rulings/$slice.$n.md recorded, but the supervisor did not confirm startup; inspect launch.sh status $TOPIC and $D/supervisor.log"
    echo "$PROG: not approved: the conductor hands the plan back with $D/rulings/$slice.$n.md"
  else echo "$PROG: ruling $D/rulings/$slice.$n.md recorded; launch.sh launch $TOPIC goes on with it"; fi
}
# the owner hands the plan back: done by the conductor, before its next step
cmd_amend() {
  local text=""
  while [ $# -gt 0 ]; do
    case $1 in --text) [ $# -ge 2 ] || die "$usage"; text=$2; shift 2 ;; --file) [ $# -ge 2 ] || die "$usage"; text=$(cat "$2") || refuse "cannot read $2"; shift 2 ;; *) die "$usage" ;; esac
  done
  [ -n "$text" ] || die "$usage"
  fold_load; [ -n "${F[last]}" ] || refuse "delivery has not started: the plan is changed in planning, the ordinary way"
  [ ! -f "$TOPIC/plan.amend" ] || refuse "the plan is handed back already: plan.amend waits for planning"
  [ -z "${F[landed]}" ] || refuse "the topic has landed"
  printf '%s\n' "$text" > "$D/amend" || refuse "cannot write $D/amend"
  rm -f "$D/approved" || refuse "cannot withdraw the earlier approval"
  if alive && ! parked; then echo "$PROG: the plan goes back at the topic's next step; the step that runs finishes first"
  else echo "$PROG: recorded; the next launch hands the plan back before anything else: launch.sh launch $TOPIC"; fi
}
# the owner has the slices from one on done again: done by the conductor when
# it starts, before anything else
cmd_redo() {
  local from="" text="" id prev="" tip co
  while [ $# -gt 0 ]; do
    case $1 in --from) [ $# -ge 2 ] || die "$usage"; from=$2; shift 2 ;; --text) [ $# -ge 2 ] || die "$usage"; text=$2; shift 2 ;; --file) [ $# -ge 2 ] || die "$usage"; text=$(cat "$2") || refuse "cannot read $2"; shift 2 ;; *) die "$usage" ;; esac
  done
  [ -n "$from" ] && [ -n "$text" ] || die "$usage"
  fold_load; [ -n "${F[last]}" ] || refuse "delivery has not started: there is nothing to do again"
  grep -qxF -- "$from" "$TOPIC/plan/order" || refuse "slice $from is not in the plan's order"
  [ -z "${F[landed]}" ] || refuse "the topic has landed"
  [ ! -f "$TOPIC/plan.amend" ] || refuse "the plan is handed back: plan.amend waits for planning"
  [ ! -e "$D/amend" ] && [ ! -e "$D/redo" ] || refuse "a hand-back or a redo is asked for already"
  ! alive || parked || refuse "the topic runs: stop it first (launch.sh stop $TOPIC), and ask again once it has parked"
  for id in $(awk -v s="$from" '$0 == s { exit } { print }' "$TOPIC/plan/order"); do
    case " ${F[done]} " in *" $id "*) prev=$id ;; *) refuse "slice $id, before $from, is not done: there is no place to go back to" ;; esac
  done
  case " ${F[done]} " in *" $from "*) ;; *) [ "${F[next]}" = "$from" ] && [ -n "${F[impl]}" ] || refuse "slice $from has not begun: there is nothing to do again" ;; esac
  if [ -n "$prev" ]; then tip=$(rows_of slice_done "$prev" | tail -1 | cut -f4); else tip=$(rows_of start_check | tail -1 | cut -f4); fi
  kv_load "$D/topic.kv"; co=${KV[checkout]:-${KV[repo]}-$(basename "$TOPIC")}
  [ -n "$tip" ] && [ -d "$co" ] && git -C "$co" merge-base --is-ancestor "$tip" HEAD 2>/dev/null \
    || refuse "cannot redo from $from: ${tip:-nothing} is no longer an ancestor of HEAD (earlier commits moved by adoption or rebase)"
  printf 'from: %s\n\n%s\n' "$from" "$text" > "$D/redo" || refuse "cannot write $D/redo"
  rm -f "$D/approved" || refuse "cannot withdraw the earlier approval"
  local drop
  drop=$(active_rulings $(awk -v s="$from" '$0 == s { f = 1 } f' "$TOPIC/plan/order") land | tr '\n' ' ')
  [ -z "$drop" ] || echo "$PROG: rulings that will stop holding: ${drop% }"
  echo "$PROG: recorded; the next launch sets the slices from $from aside and does them again: launch.sh launch $TOPIC"
}
with_lock() { # <command>...: run holding this topic's delivery lock; descendants close fd 9
  ( perl -MFcntl=:flock -e 'open(my $l, ">&=", 9) or exit 1; flock($l, LOCK_EX) or exit 1' || exit 99
    "$@" ) 9> "$D/launch.lock"
}
stop_supervisor() { # [<wait: 1 to require exit within 2s>]
  local pid i
  alive || return 0
  pid=$(kvf "$D/supervisor" pid)
  kill "$pid" 2>/dev/null || true
  [ -z "${1:-}" ] && return 0
  for ((i = 0; i < 20; i++)); do alive || return 0; sleep 0.1; done
  refuse "the previous supervisor (pid $pid) did not stop; inspect it before launching again"
}
launch_rows() { complete "$D/ledger.tsv" 2>/dev/null | awk -F'\t' '$2 == "launch" { n++ } END { print n + 0 }'; }
# supervise [<workflow root>]: start the supervisor detached from host agent
# env vars (in its own Linux user-systemd scope when available) and confirm it
# took over. rc 0 confirmed · 1 exited before starting the conductor (safe to
# roll back caller state) · 2 uncertain (do not roll back).
supervise() {
  local root=${1:-$(kvf "$D/workflow" path)} before attempt sup_pid i
  before=$(launch_rows)
  attempt="$$.$(date +%s).$RANDOM"
  sup_pid=$(
    exec 9>&-
    plat_clean_host_env
    export WF_LAUNCH_ID="$attempt"
    if plat_user_systemd; then
      p=$(systemd-run --user --quiet --scope -- bash -c 'nohup bash "$1" "$2" >> "$3" 2>&1 < /dev/null & echo $!' \
        _ "$root/delivery-workflow/supervise.sh" "$TOPIC" "$D/supervisor.log" 2>/dev/null < /dev/null)
      case $p in ''|*[!0-9]*) ;; *) echo "$p"; exit 0 ;; esac
    fi
    nohup bash "$root/delivery-workflow/supervise.sh" "$TOPIC" >> "$D/supervisor.log" 2>&1 < /dev/null &
    echo $!
  )
  case $sup_pid in ''|*[!0-9]*) sup_pid="" ;; esac
  for ((i = 0; i < 50; i++)); do
    [ "$(launch_rows)" -gt "$before" ] && return 0
    if [ "$(kvf "$D/supervisor" attempt)" = "$attempt" ]; then
      [ "$(kvf "$D/supervisor" stopped)" != crashes ] || return 2
      alive || { [ "$(launch_rows)" -gt "$before" ] && return 0 || return 2; }
    elif [ -z "$sup_pid" ] || ! kill -0 "$sup_pid" 2>/dev/null; then
      [ "$(launch_rows)" -gt "$before" ] && return 0
      [ "$(kvf "$D/supervisor" attempt)" = "$attempt" ] && return 2
      return 1
    fi
    sleep 0.1
  done
  [ "$(launch_rows)" -gt "$before" ] || { [ "$(kvf "$D/supervisor" attempt)" = "$attempt" ] && alive; } && return 0
  return 2
}

cmd_ack() {
  parked || refuse "the topic is not parked: there is nothing to acknowledge"
  printf 'park=%s\nt=%s\n' "$(kvf "$P" id)" "$(date +%s)" > "$D/ack"
  echo "$PROG: the repeat notices pause for one interval; the park stands"
}

cmd_land() {
  local rc
  fold_load; [ -n "${F[awaiting]}" ] && ! parked && ! alive && [ ! -e "$D/amend" ] && [ ! -e "$D/redo" ] \
    || refuse "the topic is not waiting for approval: launch.sh status $TOPIC"
  signed
  printf 't=%s\n' "$(date +%s)" > "$D/approved"
  rm -f "$D/stop"
  supervise; rc=$?
  if [ "$rc" -eq 1 ]; then
    rm -f "$D/approved"
    refuse "the supervisor exited before starting the conductor (see $D/supervisor.log); approval was not kept"
  elif [ "$rc" -ne 0 ]; then
    refuse "could not confirm that the supervisor took over; inspect launch.sh status $TOPIC, $D/supervisor.log and $D/ledger.tsv before acting again"
  fi
  echo "$PROG: approved; the conductor lands the topic"
}

# the report the owner reads before he approves the landing
land_report() {
  local r f d l v n who base head
  [ -f "$D/topic.kv" ] || { echo "the topic is not waiting for approval"; return 0; }
  kv_load "$D/topic.kv"
  l=$(complete "$D/ledger.tsv" 2>/dev/null); v=$(live_rows); fold_load
  r=$(awk -F'\t' -v g="${F[gen]:-0}" 'NR > g && $2 == "await_approval" { last = $0 } END { print last }' <<< "$l")
  [ -n "$r" ] && [ -n "${F[awaiting]}${F[landed]}" ] && [ ! -e "$D/redo" ] && [ ! -e "$D/amend" ] || { echo "the topic is not waiting for approval"; return 0; }
  base=$(field "$r" onto); head=$(field "$r" head)
  echo "commits, on top of $base (the base recorded at approval):"
  git -C "${KV[repo]}" log --reverse --format='  %h %s' "$base..$head"
  echo "final gates: ${F[final]%% *}$(awk -F'\t' -v g="${F[gen]}" 'NR > g && $2 == "final_gate" { p = q; q = $0 } END { exit p !~ /\tresult=repaired/ }' <<< "$l" && echo ', after one repair')"   # the last run came right after a repair, in this generation
  f=$(awk '/^## Before landing[ \t]*$/ { on = 1; next } /^##? / { on = 0 } on && NF' "$TOPIC/plan/context.md" 2> /dev/null)   # the section, to the next of its level
  [ -z "$f" ] || { echo "before landing, the plan leaves to the owner:"; sed 's/^/  /' <<< "$f"; }
  echo "remote: $(field "$r" remote)"
  r=$(awk -F'\t' '$2 == "rebase_begin"' <<< "$v" | grep -c .); n=$(grep -c $'\tinput=rebase\tattempt=1\t' <<< "$v")
  echo "rebases: $r$( [ "$r" -eq 0 ] || echo ", a session resolving conflicts in $n of them")"
  [ ! -s "$D/land-anchors" ] || { echo "code the plan rests on that changed on the target:"; sed 's/^/  /' "$D/land-anchors"; }
  echo "notes the reviews left:"
  while IFS= read -r d; do
    [ -n "$d" ] || continue
    for f in "$D/sessions/$d"/findings/*.md; do [ -e "$f" ] && [ "$(hdr "$f" class | sed -n 1p)" = note ] && echo "  $(hdr "$f" title | sed -n 1p) ($f)"; done
  done < <(awk -F'\t' '$2 == "review" { for (i = 6; i <= NF; i++) if ($i ~ /^dir=/) print substr($i, 5) }' <<< "$v")
  echo "fixes with nothing blocking, not reviewed again:"; awk -F'\t' '$2 == "fix" && /blocking=no/ { print "  " ($3 == "land" ? "the landing" : "slice " $3) ", after " substr($6, 7) }' <<< "$v"
  echo "blocking findings the owner accepted:"
  awk -F'\t' '$2 == "accepted" { print $3 "\t" $0 }' <<< "$v" | while IFS=$'\t' read -r slice r; do
    for f in "$D/sessions/$(field "$r" review)"/findings/*.md; do [ -e "$f" ] && [ "$(hdr "$f" class | sed -n 1p)" = blocking ] && echo "  slice $slice: $(hdr "$f" title | sed -n 1p) ($f)"; done
    echo "    accepted by $(field "$r" ruling)"
  done
  echo "commits adopted from outside:"; awk -F'\t' '$2 == "adopt"' <<< "$v" | tr '\t' '\n' | sed -n -E 's/^(changed|added)=(.*)/  \1: \2/p'
  echo "rulings:"; for f in $(active_rulings); do
    who=""; [ "$(hdr "$D/rulings/$f" by | sed -n 1p)" != pilot ] || who=" (the pilot's)"
    echo "  $f$who: $(sed '1,/^$/d' "$D/rulings/$f" | head -1)"
  done
  echo "what the implementers declared:"; [ ! -s "$D/notes.md" ] || { n=$(awk 'END { print NR }' "$D/notes.md"); echo "  $D/notes.md (${n:-?} $([ "${n:-}" = 1 ] && echo line || echo lines))"; }
}

# status --slices: each stretch of the run (the start, every slice of the
# plan, the landing) with its clocks and its counts
slices_table() {
  local t line name from to done parked quota approval ses rep fix rev com gates ran down state commits s co planned
  t=$(tally "$TOPIC" "$(clock_end "$TOPIC" "$(date +%s)")"); fold_load
  [ -f "$D/topic.kv" ] && kv_load "$D/topic.kv"; co=${KV[checkout]:-${KV[repo]:-}-$(basename "$TOPIC")}
  printf '%-7s %-9s %-8s %-8s %-7s %-5s %-7s %-6s %-6s %s\n' stretch state commits sessions repairs fixes reviews gates work down
  for name in start $(cat "$TOPIC/plan/order" 2>/dev/null) land; do
    line=$(awk -F'\t' -v g="$name" '$1 == (g "")' <<< "$t")
    planned=""; [ ! -f "$TOPIC/plan/slices/$name.md" ] || planned=$(hdr "$TOPIC/plan/slices/$name.md" commit | grep -c .)
    if [ -z "$line" ]; then
      [ -n "$planned" ] && printf '%-7s %-9s %s\n' "$name" "to do" "0/$planned"
      continue
    fi
    IFS=$'\t' read -r _ from to done parked quota approval ses rep fix rev com gates ran <<< "$line"
    down=$((parked + quota + approval)); state="under way"; [ "$done" = 0 ] || state=done
    commits=-
    if [ -n "$planned" ]; then
      if [ "$done" = 1 ]; then commits="$com/$planned"
      else commits="$(git -C "$co" rev-list --count "${F[tip]}..HEAD" 2>/dev/null || echo '?')/$planned"; fi
    fi
    printf '%-7s %-9s %-8s %-8s %-7s %-5s %-7s %-6s %-6s %s\n' "$name" "$state" "$commits" "$ses" "$rep" "$fix" "$rev" "$(dur "$gates")" "$(dur $((ran - down)))" "$(dur "$down")"
  done
  printf '\nwork: the time a stretch ran. down: the time it stood still, waiting for the\n'
  printf "owner's answer to a park, for a quota limit to lift, or for his approval.\n"
  printf 'gates: the time the gates ran in it. sessions: the fresh sessions it took.\n'
}

# wait: back when the topic needs someone (it parked, waits for approval,
# landed, broke, or nothing drives it) or when a slice was done since the
# wait began; prints the monitor's state line and the slices done.
slices_done() { fold_load; awk '{ print NF }' <<< "${F[done]}"; }
cmd_wait() {
  local st n0
  n0=$(slices_done)
  while :; do
    st=$(bash "$HERE/monitor.sh" "$TOPIC" --once 2>/dev/null | sed -n 1p)
    case $st in state=RUNNING*|state=LIMIT_WAIT*) [ "$(slices_done)" = "$n0" ] || break ;; *) break ;; esac
    sleep 2
  done
  printf '%s\nslices_done=%s\n' "$st" "$(slices_done)"
}

cmd_status() {
  case ${1:-} in
    '') exec bash "$HERE/monitor.sh" "$TOPIC" --once ;;
    --slices) slices_table ;;
    --rounds) tally "$TOPIC" "$(clock_end "$TOPIC" "$(date +%s)")" rounds | when ;;
    --land) land_report ;;
    --park) parked || { echo "not parked"; return 0; }; cat "$P"; [ ! -f "$D/park.screen" ] || { echo "--- the screen when it parked:"; tail -20 "$D/park.screen"; } ;;
    --roles) roles_status ;;
    *) die "$usage" ;;
  esac
}

case $CMD in
  launch) mkdir -p "$D" || refuse "cannot write $D"; with_lock cmd_launch "$@" ;;
  stop|rule|amend|redo|ack|land)
    if [ -d "$D" ]; then with_lock "cmd_$CMD" "$@"; else "cmd_$CMD" "$@"; fi ;;
  status) cmd_status "$@" ;;
  wait) cmd_wait ;;
  *) die "$usage" ;;
esac
