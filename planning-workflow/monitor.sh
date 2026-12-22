#!/usr/bin/env bash
# monitor.sh — where a topic's planning stands, as a terminal panel
# (protocol.md, "Watching a topic").
#
#   monitor.sh <topic> [--once] [--no-color]
#
# Without --once the panel is drawn every 2 seconds, again only when it
# changed; the gate's readings and the pins are read again every 30 seconds.
set -uo pipefail
export LC_ALL=C
PROG=monitor
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib.sh"
. "$WF_ROOT/runner/lib/panel.sh"

panel_args "$@" || die "usage: monitor.sh <topic> [--once] [--no-color]"
TOPIC=$(topic_dir "$ARG") || exit 2
P="$TOPIC/planning"; NAME=$(basename "$TOPIC")

# the slow readings, kept between frames in the panel's own shell: the gate's
# output, its numbers by name (RD, nothing before the gate could be read), the pins
GATE=""; PINS=""; SLOW_T=0; declare -A RD=()
slow() {
  local now name path sha at l
  now=$(date +%s); [ $((now - SLOW_T)) -ge 30 ] || return 0
  SLOW_T=$now; GATE=""; PINS=""; RD=()
  [ -d "$TOPIC/plan" ] && [ -f "$TOPIC/topic.kv" ] || return 0
  GATE=$(bash "$HERE/converge_check.sh" "$TOPIC" 2>&1)
  while IFS= read -r l; do [[ $l != [a-z]*=* ]] || [ -n "${RD[${l%%=*}]+x}" ] || RD[${l%%=*}]=${l#*=}; done <<< "$GATE"
  [ -f "$TOPIC/plan/pins" ] || return 0
  while IFS=$'\t' read -r name path sha; do
    if ! at=$(git -C "$path" rev-parse -q --verify HEAD 2>/dev/null); then PINS+="$name"$'\t'"$path"$'\t'"$sha"$'\t'missing$'\n'
    elif [ "$at" != "$sha" ]; then PINS+="$name"$'\t'"$path"$'\t'"$sha"$'\t'"moved to ${at:0:12}"$'\n'
    elif ! git_clean "$path" --tracked; then PINS+="$name"$'\t'"$path"$'\t'"$sha"$'\t'"holds changes"$'\n'
    else PINS+="$name"$'\t'"$path"$'\t'"$sha"$'\t'ok$'\n'; fi
  done < <(rows_good "$TOPIC/plan/pins" 3)
}

load() {
  local d t
  KV=(); KV_ORDER=(); [ ! -f "$TOPIC/topic.kv" ] || kv_load "$TOPIC/topic.kv"
  AMEND=""; [ ! -f "$TOPIC/plan.amend" ] || AMEND=1
  HASH=""; [ ! -d "$TOPIC/plan" ] || HASH=$(plan_hash "$TOPIC/plan")
  CONVERGED=""
  [ -n "$AMEND" ] || [ ! -f "$TOPIC/plan.converged" ] || { hdr_get "$TOPIC/plan.converged" hash; [ "$REPLY" != "$HASH" ]; } || CONVERGED=1
  # every session, oldest first; those at work, and those handed back
  ALL=(); RUNNING=(); HELD=()
  while IFS=$'\t' read -r t d; do [ -n "$d" ] && ALL+=("$d"); done \
    < <(for d in "$P"/sessions/*; do [ ! -f "$d/dispatch.kv" ] || { kv_get "$d/dispatch.kv" t; printf '%s\t%s\n' "$REPLY" "$d"; }; done | sort -t $'\t' -k1,1n)
  for d in "${ALL[@]}"; do
    ses_read "$d" || continue
    case ${PSES[state]:-} in
      running|waiting) ! ses_live || RUNNING+=("$d") ;;
      starting) t=$(plat_starttime "${PSES[waiter_pid]:-}" 2>/dev/null) && [ "$t" = "${PSES[waiter_start]:-}" ] && RUNNING+=("$d") ;;   # in line for a slot
      held) ! ses_live || HELD+=("$d") ;;
    esac
  done
}

proposed() { local id v; while IFS= read -r id && IFS= read -r v; do [ "$v" != proposed ] || printf '%s\n' "$id"; done < <(rows "$P/decisions.md" D | cells 1); }
proposed_files() { # -> uniquely matched brief files from proposed rows' col 2 ("brief <n>"), then decisions.md
  local f head n hit hits out="" seen=""
  while IFS= read -r n; do
    [ -n "$n" ] || continue
    case " $seen " in *" $n "*) continue ;; esac; seen+=" $n"; hit=""; hits=0
    for f in "$P"/briefs/*.md; do
      [ -f "$f" ] || continue
      head=$(grep -m1 '^#[[:space:]]' "$f" 2>/dev/null)
      if [[ $head =~ ^#[[:space:]]+[Bb]rief[[:space:]]+$n([^0-9]|$) ]]; then hit=$f; hits=$((hits + 1)); fi
    done
    [ "$hits" -ne 1 ] || out+="planning/briefs/$(basename "$hit"), "
  done < <(rows "$P/decisions.md" D | awk '{
    s = $0; gsub(/\\[|]/, "\001", s); sub(/[ \t]*[|][ \t\r]*$/, "", s); nf = split(s, c, "|")
    st = c[nf]; gsub(/^[ \t]+|[ \t]+$/, "", st)
    if (st == "proposed" && nf >= 3 && match(c[3], /[Bb]rief[ \t]+[0-9]+/)) {
      x = substr(c[3], RSTART, RLENGTH); sub(/^[Bb]rief[ \t]+/, "", x); print x
    } }')
  printf '%splanning/decisions.md' "$out"
}
last_of() { local d l=""; for d in "${ALL[@]}"; do kv_get "$d/dispatch.kv" kind; [ "$REPLY" != "$1" ] || l=$d; done; printf '%s' "$l"; }   # <kind> -> its latest session
# broken -> the kinds of session whose latest one failed on its third attempt
broken() {
  local d k; local -A last=()
  for d in "${ALL[@]}"; do kv_get "$d/dispatch.kv" kind; k=$REPLY; kv_get "$d/dispatch.kv" lens; last[$k $REPLY]=$d; done
  for k in "${!last[@]}"; do
    d=${last[$k]}; kv_get "$d/dispatch.kv" attempt; [ "$REPLY" = 3 ] || continue
    kv_get "$d/outcome.kv" status; [ "$REPLY" != failed ] || printf '%s\n' "${d##*/}"
  done
}
zero() { [ -n "$GATE" ] && [ "${RD[facts]:-}${RD[decisions]:-}${RD[structure]:-}${RD[review]:-}${RD[executable]:-}" = 00000 ]; }

stages() {
  local f d s r c g rounds=$1 lenses="meta red arch"
  [ -z "$AMEND" ] || lenses=diff
  f=todo; [ ! -f "$P/facts.md" ] || { f=now; [ "${RD[facts]:-}" != 0 ] || f=done; }
  d=todo; [ ! -f "$P/design.md" ] || { d=now; [ "${RD[decisions]:-}" != 0 ] || d=done; }
  s=todo; [ ! -f "$TOPIC/plan/order" ] || { s=now; [ "${RD[structure]:-}" != 0 ] || s=done; }
  r=todo; for l in $lenses; do [ ! -d "$P/sessions/review-$l-1" ] || r=now; done
  [ "$r" = todo ] || grep -q '^converge_check: review: there is no result from' <<< "$GATE" || r=done
  c=todo; [ "$rounds" -eq 0 ] || { c=now; [ "${RD[review]:-}${RD[executable]:-}" != 00 ] || c=done; }
  g=todo; if [ -n "$CONVERGED" ]; then g=done; elif zero; then g=now; fi
  row stages "$(mark "$f" facts) $(mark "$d" design) $(mark "$s" draft) $(mark "$r" review) $(mark "$c" closing) $(mark "$g" sign)"
  if [ -n "$GATE" ] && [ -n "${RD[facts]:-}" ]; then
    row gate "facts ${RD[facts]:-} · decisions ${RD[decisions]:-} · structure ${RD[structure]:-} · review ${RD[review]:-} · executable ${RD[executable]:-}"
    [ "${RD[unread]:-0}" -eq 0 ] || cont "${RD[unread]} slice(s) unread (waiting for execution read)"
  fi
  [ ! -f "$TOPIC/plan/order" ] || row plan "$(plan_size)"
}
plan_size() { # -> how many slices, planned commits, and slices marked high-risk
  local id f v n=0 c=0 h=0
  while IFS= read -r id || [ -n "$id" ]; do
    [ -n "$id" ] || continue; n=$((n + 1)); f="$TOPIC/plan/slices/$id.md"; [ -f "$f" ] || continue
    hdr_vals "$f" commit; for v in "${HDRS[@]}"; do [ -z "$v" ] || c=$((c + 1)); done
    hdr_get "$f" risk; [ "$REPLY" != high ] || h=$((h + 1))
  done < "$TOPIC/plan/order"
  echo "$n slices · $c commits · $h high-risk"
}

# result <session dir> <now> -> how the session went, in a few words
result() {
  local d=$1 st out t a b c
  ses_read "$d"; st=${PSES[state]:-}; kv_get "$d/outcome.kv" status; out=$REPLY; kv_get "$d/dispatch.kv" t; t=$REPLY
  case $st in
    running|waiting|starting) printf 'at work %s' "$(dur $(($2 - $t)))"; return 0 ;;
    held) printf 'handed back: %s' "$out"; return 0 ;;
  esac
  case $out in
    done)
      kv_get "$d/result.kv" status
      if [ "$REPLY" != done ]; then printf 'blocked: it could not do its work'
      else kv_get "$d/dispatch.kv" kind; case $REPLY in
        verify) a=$(grep -c '^F-[0-9]*=verified' "$d/result.kv"); b=$(grep -c '^F-[0-9]*=disputed' "$d/result.kv"); printf '%s verified, %s disputed' "$a" "$b" ;;
        review) a=$(grep -ciE '^[[:space:]]*finding\.[^=]+=[[:space:]]*blocking[[:space:]]*$' "$d/result.kv"); b=$(grep -ciE '^[[:space:]]*finding\.[^=]+=[[:space:]]*note[[:space:]]*$' "$d/result.kv"); printf '%s blocking, %s notes' "$a" "$b" ;;
        reread) a=$(grep -ciE '^[[:space:]]*closed\.[^=]+=[[:space:]]*(fixed|refuted)[[:space:]]*$' "$d/result.kv"); b=$(grep -ciE '^[[:space:]]*closed\.[^=]+=[[:space:]]*no[[:space:]]*$' "$d/result.kv"); c=$(grep -ciE '^[[:space:]]*finding\.[^=]+=[[:space:]]*blocking[[:space:]]*$' "$d/result.kv")
                printf '%s closed, %s hold, %s new' "$a" "$b" "$c" ;;
        execution) kv_get "$d/result.kv" gaps; printf 'gaps %s' "$REPLY" ;;
        *) printf done ;;
      esac; fi
      kv_get "$d/outcome.kv" t; printf ' · %s' "$(dur $(( $REPLY - $t )))" ;;
    '') printf 'ended with no outcome' ;;
    *) kv_get "$d/outcome.kv" reason; printf '%s %s' "$out" "$REPLY" ;;
  esac
}

render() {
  local drew=0 st reason="" why=() files=() next=() ids d rounds first i
  NOW=$(date +%s); load
  rounds=${RD[rounds]:-}; rounds=${rounds:-0}        # the closing rounds the gate counted
  # what the owner is needed for, each with the files behind it; the first is
  # named on the line a program reads
  need() { reason=${reason:-$1}; why+=("$2"); files+=("$3"); next+=("$4"); }   # <reason> <why> <files> <what to do>
  [ "${#HELD[@]}" -eq 0 ] || need handed_back "a session was handed back ($(kvf "${HELD[0]}/outcome.kv" status))" \
    "planning/sessions/$(basename "${HELD[0]}")" "take it up: runner/run.sh wait <that session>"
  ids=$(broken | tr '\n' ' '); [ -z "${ids// }" ] || need broken "a session failed on its third attempt" \
    "$(for i in $ids; do printf 'planning/sessions/%s ' "$i"; done)" "read its saved screen and pane log; its reading stays open until one returns"
  ids=$(proposed | tr '\n' ' '); [ -z "${ids// }" ] || need brief "a brief waits for your answers: ${ids% } proposed" \
    "$(proposed_files)" "answer it; your words go into the decisions"
  if zero && [ -z "$CONVERGED" ]; then need sign "every reading is 0: the plan can be signed" "plan/, and converge_check.sh <topic> report" "read them, then sign"
  elif [ -n "$GATE" ] && ! zero && [ "$rounds" -ge 2 ] && [ "${#RUNNING[@]}" -eq 0 ] \
       && { [ "${RD[review]:-0}" -gt 0 ] || [ $(( ${RD[executable]:-0} - ${RD[unread]:-0} )) -gt 0 ]; }; then
    d=$(last_of execution); [ -n "$d" ] || d=$(last_of reread)
    need closing "$rounds closing rounds left it open" "$( [ -n "$d" ] && echo "planning/sessions/$(basename "$d")" || echo planning/sessions )" "accept review findings, answer execution gaps, cut scope, or run one more round"; fi
  if [ -n "$reason" ]; then st=NEEDS_OWNER
  elif [ "${#RUNNING[@]}" -gt 0 ]; then st=RUNNING
  elif [ -n "$CONVERGED" ]; then st=CONVERGED
  elif [ -n "$AMEND" ]; then st=AMENDMENT
  elif [ ! -f "$P/facts.md" ] && [ ! -f "$P/design.md" ] && [ "${#ALL[@]}" -eq 0 ] && [ ! -f "$TOPIC/plan/order" ]; then st=NOT_STARTED
  else st=AUTHORS_TURN; fi
  panel_head "planning · $NAME" "$TOPIC" "$((1 - ONCE))" "$NOW" "$st${reason:+ reason=$reason}"
  case $st in
    NEEDS_OWNER)
      printf '%s\n' "$(paint '1;33' '⏸ NEEDS YOU')$(paint 2 " — ${why[0]}")"
      row files "${files[0]}"
      row next "${next[0]}"
      for i in "${!why[@]}"; do [ "$i" -eq 0 ] || row also "${why[$i]}: ${files[$i]}"; done ;;
    RUNNING) printf '%s\n' "$(paint '1;32' '▶ AT WORK')$(paint 2 " — ${#RUNNING[@]} session(s)$( [ -z "$AMEND" ] || echo ', in an amendment')")" ;;
    CONVERGED) printf '%s\n' "$(paint '1;32' '✓ CONVERGED')$(paint 2 " — signed in $(hdr "$TOPIC/plan.converged" signed | sed -n 1p)")" ;;
    AMENDMENT) printf '%s\n' "$(paint '1;36' '▷ AMENDMENT')$(paint 2 " — handed back, cause $(hdr "$TOPIC/plan.amend" cause | sed -n 1p); the author's turn")" ;;
    AUTHORS_TURN)
      printf '%s\n' "$(paint '1;36' "▷ THE AUTHOR'S TURN")"
      first=$(grep -m1 '^converge_check: [a-z]*: ' <<< "$GATE" | sed 's/^converge_check: //')
      [ -z "$first" ] || row open "$first" ;;
    *) printf '%s\n' "$(paint 2 '○ NOT STARTED')" ;;
  esac
  drew=1
  [ -z "${KV[repo]:-}" ] || row repo "${KV[target]:-?} in $(clip_left $((58 - ${#KV[target]})) "$(tilde "${KV[repo]}")")"
  local pname ppath psha pstate
  while IFS=$'\t' read -r pname ppath psha pstate; do
    [ -n "$pname" ] || continue
    case $pstate in ok) pstate=$(paint 32 "at its pin") ;; *) pstate=$(paint '1;31' "$pstate") ;; esac
    row pin "$pname @ ${psha:0:12} · $pstate"; cont "$(clip_left 62 "$(tilde "$ppath")")"
  done <<< "$PINS"
  sep
  stages "$rounds"; sep
  sessions_block "${RUNNING[0]:-}" "${RUNNING[@]}" "${HELD[@]}"; sep
  first=1
  for d in "${RUNNING[@]}"; do
    i=$(ses_clocks "$d" "$NOW" line); kv_get "$d/dispatch.kv" attempt; st=$REPLY
    [ "${st:-1}" -le 1 ] || i+=" · attempt $st of 3"
    if [ "$first" -eq 1 ]; then row clocks "$(printf '%-15s %s' "${d##*/}" "$i")"; first=0; else cont "$(printf '%-15s %s' "${d##*/}" "$i")"; fi
  done
  [ "$rounds" -eq 0 ] || [ -n "$CONVERGED" ] || row closing "$( [ "$rounds" -le 2 ] && echo "round $rounds of 2" || echo "round $rounds (past 2)" )"
  sep
  for d in "${ALL[@]:$(( ${#ALL[@]} > 8 ? ${#ALL[@]} - 8 : 0 ))}"; do
    kv_get "$d/dispatch.kv" t; printf '  @%s@  %-16s %s\n' "$REPLY" "${d##*/}" "$(result "$d" "$NOW")"
  done | recent sessions 'none yet'
  rule
  notify_row "${KV[notify.cmd]:-}"
  panel_foot "reads the topic only · writes nothing · the author and the owner act"
}

panel_loop render "$ONCE" slow
