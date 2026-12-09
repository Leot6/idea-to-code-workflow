#!/usr/bin/env bash
# plan_check.sh — is this a plan as PLAN.md defines one?
#
#   plan_check.sh check <topic>       the structure of <topic>/plan
#   plan_check.sh hash <topic>        print the plan hash
#   plan_check.sh converged <topic>   does the plan hash equal plan.converged's?
#   plan_check.sh topic <topic> planning|delivery
set -uo pipefail
export LC_ALL=C
PROG=plan_check
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

PROBLEMS=0
bad() { echo "$PROG: $*"; PROBLEMS=$((PROBLEMS + 1)); }
verdict() { # <what was checked>
  [ "$PROBLEMS" -eq 0 ] && { echo "$PROG: $1 holds"; exit 0; }
  echo "$PROG: $1 does not hold: $PROBLEMS problem(s)"; exit 1
}

# One required section: the heading alone on a line, then at least one
# non-blank line before the next "## " heading or the end of the file.
section_filled() { # <file> <heading> -> rc 0 filled · 1 absent · 3 empty
  awk -v h="$2" '
    { line = $0; sub(/[ \t\r]+$/, "", line) }
    line == h { seen = 1; inside = 1; next }
    inside && /^## / { inside = 0 }
    inside && line != "" { filled = 1 }
    END { exit seen ? (filled ? 0 : 3) : 1 }' "$1"
}

check_slice() { # <plan> <id> <1-based position in order>
  local plan=$1 id=$2 pos=$3 f="$1/slices/$2.md" k v n sec rc afters
  while IFS= read -r k; do
    case $k in
      after|risk|commit) ;;
      \?*) bad "slice $id: header line is not \"key: value\": ${k#\?}" ;;
      *) bad "slice $id: unknown header key: $k" ;;
    esac
  done < <(hdr_keys "$f")
  hdr_vals "$f" after; [ "${#HDRS[@]}" -le 1 ] || bad "slice $id: after appears more than once"
  read -ra afters <<< "${HDRS[0]:-}"
  for v in "${afters[@]}"; do
    n=${ORDER_AT[$v]:-}
    if [ -z "$n" ]; then bad "slice $id: after names $v, which is not in order"
    elif [ "$n" -ge "$pos" ]; then bad "slice $id: after names $v, which does not come earlier in order"; fi
  done
  hdr_vals "$f" risk; [ "${#HDRS[@]}" -le 1 ] || bad "slice $id: risk appears more than once"
  v=${HDRS[0]:-}
  [ "${#HDRS[@]}" -eq 0 ] || [ "$v" = high ] || bad "slice $id: risk is \"$v\"; the only value is high"
  hdr_vals "$f" commit; n=0
  for v in "${HDRS[@]}"; do
    n=$((n + 1))
    [[ $v =~ ^[1-9][0-9]*[[:space:]]+[^[:space:]] ]] || bad "slice $id: commit line $n is not \"<lines> <summary>\": $v"
  done
  [ "$n" -ge 1 ] || bad "slice $id: no commit line"
  for sec in "## What" "## Why" "## Self-check"; do
    section_filled "$f" "$sec"; rc=$?
    case $rc in 1) bad "slice $id: no \"$sec\" section" ;; 3) bad "slice $id: the \"$sec\" section is empty" ;; esac
  done
}

check_pins() { # <plan>
  local plan=$1 name path sha head n
  [ -f "$plan/pins" ] || { bad "no pins file"; return; }
  [ -s "$plan/pins" ] || bad "pins is empty"
  while IFS= read -r n; do
    bad "pins line $n is not name, path, commit separated by TABs"
  done < <(rows_bad "$plan/pins" 3)
  while IFS=$'\t' read -r name path sha; do
    is_id "$name" || { bad "pin $name: a pin's name is [A-Za-z0-9_-]+"; continue; }
    head=$(git -C "$path" rev-parse HEAD 2>/dev/null) || { bad "pin $name: $path is not a git checkout"; continue; }
    [ "$head" = "$sha" ] || bad "pin $name: its checkout is at $head, not at the pinned $sha"
    [ -z "$(git -C "$path" status --porcelain --untracked-files=no 2>/dev/null)" ] || bad "pin $name: its checkout has modified tracked files"
  done < <(rows_good "$plan/pins" 3)
  n=$(rows_good "$plan/pins" 3 | cut -f1 | sort | uniq -d | tr '\n' ' ')
  [ -z "$n" ] || bad "pins: a name appears twice: $n"
}

check_anchors() { # <plan>
  local plan=$1 id pin path start end name n; local -A lines=()
  [ -f "$plan/anchors" ] || return 0
  while IFS= read -r n; do
    bad "anchors line $n is not id, pin, path, start, end, name separated by TABs"
  done < <(rows_bad "$plan/anchors" 6)
  while IFS=$'\t' read -r id pin path start end name; do
    if ! is_id "$id" || ! is_pos_int "$start" || ! is_pos_int "$end" || [ "$start" -gt "$end" ]; then
      bad "anchor $id: its id is [A-Za-z0-9_-]+ and its lines are numbers, start <= end"; continue
    fi
    pin_get "$plan" "$pin" || { bad "anchor $id: no pin named $pin"; continue; }
    # a file's lines at its pin are counted once for all its anchors; nothing: it is not a file there
    [ -n "${lines[$pin $path]+x}" ] || lines[$pin $path]=$(git -C "$PIN_PATH" cat-file blob "$PIN_SHA:$path" 2>/dev/null | awk 'END { print NR }') || lines[$pin $path]=""
    n=${lines[$pin $path]}
    [ -n "$n" ] || { bad "anchor $id: $path is not a file at pin $pin"; continue; }
    [ "$n" -ge "$end" ] || bad "anchor $id: $path has $n lines at pin $pin, the region ends at $end"
  done < <(rows_good "$plan/anchors" 6)
  n=$(rows_good "$plan/anchors" 6 | cut -f1 | sort | uniq -d | tr '\n' ' ')
  [ -z "$n" ] || bad "anchors: an id appears twice: $n"
}

# ORDER_N: how many lines of order are that text; ORDER_AT: the first of them
declare -A ORDER_N=() ORDER_AT=()
cmd_check() {
  local id pos=0 f
  plan_of "$1"
  # a file the check cannot read is counted: read as empty, a table would say there is nothing to check
  for f in "$PLAN"/context.md "$PLAN"/invariants.md "$PLAN"/order "$PLAN"/pins "$PLAN"/anchors "$PLAN"/slices/*.md; do
    [ ! -e "$f" ] || [ -r "$f" ] || bad "${f#"$PLAN"/} cannot be read"
  done
  for f in context.md invariants.md; do [ -s "$PLAN/$f" ] || bad "$f is missing or empty"; done
  if [ ! -f "$PLAN/order" ]; then bad "no order file"
  else
    while IFS= read -r id || [ -n "$id" ]; do
      pos=$((pos + 1)); [ -n "$id" ] || continue
      ORDER_N[$id]=$(( ${ORDER_N[$id]:-0} + 1 )); [ -n "${ORDER_AT[$id]:-}" ] || ORDER_AT[$id]=$pos
    done < "$PLAN/order"
    pos=0
    while IFS= read -r id || [ -n "$id" ]; do
      pos=$((pos + 1))
      is_id "$id" || { bad "order line $pos is not a slice id: \"$id\""; continue; }
      [ "${ORDER_N[$id]}" -eq 1 ] || { bad "order lists $id more than once"; continue; }
      [ -f "$PLAN/slices/$id.md" ] || { bad "order lists $id, and slices/$id.md does not exist"; continue; }
      check_slice "$PLAN" "$id" "$pos"
    done < "$PLAN/order"
    [ "$pos" -ge 1 ] || bad "order is empty"
    for f in "$PLAN"/slices/*.md; do
      [ -e "$f" ] || continue
      id=${f##*/}; id=${id%.md}
      [ -n "${ORDER_N[$id]:-}" ] || bad "slices/$id.md is not listed in order"
    done
  fi
  check_pins "$PLAN"
  check_anchors "$PLAN"
  verdict "the plan's structure"
}

cmd_converged() {
  local want have
  plan_of "$1"
  [ -f "$TOPIC/plan.converged" ] || { echo "$PROG: no plan.converged: this plan has not converged"; exit 1; }
  hdr_get "$TOPIC/plan.converged" hash; want=$REPLY
  have=$(plan_hash "$TOPIC/plan") || die "cannot hash $TOPIC/plan"
  [ "$want" = "$have" ] && { echo "$PROG: the plan is the one that converged ($have)"; exit 0; }
  echo "$PROG: the plan changed after it converged: plan.converged says ${want:-nothing}, the plan is $have"; exit 1
}

ROLES="verifier meta red arch execution implementer reviewer"
is_role() { case " $ROLES " in *" $1 "*) return 0 ;; esac; return 1; }

role_complete() { # <role> <why it is needed>
  local k
  for k in backend model effort; do
    [ -n "${KV[$1.$k]:-}" ] || bad "topic.kv: $1.$k is not set ($2)"
  done
}

cmd_topic() {
  local topic stage key rest id role k repo v needed
  topic=$(topic_dir "$1") || exit 2; stage=$2
  [ -f "$topic/topic.kv" ] || die "no topic.kv in $topic"
  is_id "$(basename "$topic")" || bad "the topic's directory name is not [A-Za-z0-9_-]+: $(basename "$topic")"
  kv_load "$topic/topic.kv"
  while IFS= read -r v; do [ -z "$v" ] || bad "topic.kv: $v"; done <<< "$KV_BAD"
  for key in "${KV_ORDER[@]}"; do
    case $key in
      repo|target|branch|checkout|prepare|rules|notify.cmd) ;;
      cap.file_lines)   # a number, then the project's own words for what one number does not say
        is_pos_int "${KV[$key]%%[!0-9]*}" || bad "topic.kv: $key does not begin with a positive number: ${KV[$key]}" ;;
      cap.commit_lines|slice.max_commits|slice.max_diff_lines|slice.max_files)
        is_pos_int "${KV[$key]}" || bad "topic.kv: $key is not a positive number: ${KV[$key]}" ;;
      commit.subject_regex)
        printf '' | grep -E -- "${KV[$key]}" > /dev/null 2>&1; [ $? -le 1 ] || bad "topic.kv: commit.subject_regex is not a valid extended regular expression" ;;
      commit.trailers|commit.forbid_trailers) ;;
      gate.slice.*|gate.final.*)
        is_id "${key#gate.*.}" || bad "topic.kv: the gate name in $key is not [A-Za-z0-9_-]+"
        [ -n "${KV[$key]}" ] || bad "topic.kv: $key has no command" ;;
      slice.*.*.*)
        rest=${key#slice.}; id=${rest%%.*}; rest=${rest#*.}; role=${rest%%.*}; k=${rest#*.}
        { [ "$role" = implementer ] || [ "$role" = reviewer ]; } && case $k in backend|model|effort) true ;; *) false ;; esac || { bad "topic.kv: unknown key: $key"; continue; }
        [ -n "${KV[$key]}" ] || bad "topic.kv: $key has no value"
        [ ! -f "$topic/plan/order" ] || grep -qxF -- "$id" "$topic/plan/order" || bad "topic.kv: $key names slice $id, which the plan does not have" ;;
      *.backend|*.model|*.effort)
        is_role "${key%.*}" || bad "topic.kv: unknown key: $key" ;;
      *) bad "topic.kv: unknown key: $key" ;;
    esac
  done
  for key in repo target; do [ -n "${KV[$key]:-}" ] || bad "topic.kv: $key is not set"; done
  repo=${KV[repo]:-}
  if [ -n "$repo" ]; then
    if [[ $repo != /* ]] || ! git -C "$repo" rev-parse --git-dir > /dev/null 2>&1; then bad "topic.kv: repo is not the absolute path of a git repository: $repo"; repo=""
    elif [ -n "${KV[target]:-}" ] && ! git -C "$repo" rev-parse -q --verify "refs/heads/${KV[target]}" > /dev/null; then bad "topic.kv: target is not a branch of the repository: ${KV[target]}"; fi
  fi
  if [ -n "${KV[rules]:-}" ]; then
    v=${KV[rules]}
    if [[ $v == /* ]]; then [ -f "$v" ] || bad "topic.kv: the rules file does not exist: $v"
    elif [ -n "$repo" ] && [ -n "${KV[target]:-}" ]; then
      [ "$(git -C "$repo" cat-file -t "${KV[target]}:$v" 2>/dev/null)" = blob ] || bad "topic.kv: the rules file does not exist on ${KV[target]}: $v"
    fi
  fi
  case $stage in
    planning) needed=" verifier meta red arch execution " ;;
    delivery) needed=" implementer reviewer " ;;
  esac
  for role in $ROLES; do
    case $needed in
      *" $role "*) role_complete "$role" "$stage dispatches this role" ;;
      *) [ -z "${KV[$role.backend]:-}${KV[$role.model]:-}${KV[$role.effort]:-}" ] || role_complete "$role" "a role is declared whole" ;;
    esac
  done
  case $stage in
    delivery)
      [ -n "${KV[branch]:-}" ] || bad "topic.kv: branch is not set"
      [ "${KV[branch]:-}" != "${KV[target]:-x}" ] || bad "topic.kv: branch is the target branch; delivery needs a branch of its own"
      for k in slice final; do
        v=""; for key in "${KV_ORDER[@]}"; do case $key in gate.$k.*) v=1 ;; esac; done
        [ -n "$v" ] || echo "$PROG: note: no gate.$k.* is declared; that gate group is skipped"
      done ;;
  esac
  verdict "topic.kv for $stage"
}

case ${1:-} in
  check)     [ $# -eq 2 ] || die "usage: plan_check.sh check <topic>"; cmd_check "$2" ;;
  hash)      [ $# -eq 2 ] || die "usage: plan_check.sh hash <topic>"
             plan_of "$2"
             h=$(plan_hash "$PLAN") || die "cannot hash $PLAN: a file in it cannot be read"
             echo "$h" ;;
  converged) [ $# -eq 2 ] || die "usage: plan_check.sh converged <topic>"; cmd_converged "$2" ;;
  topic)     [ $# -eq 3 ] && { [ "$3" = planning ] || [ "$3" = delivery ]; } || die "usage: plan_check.sh topic <topic> planning|delivery"
             cmd_topic "$2" "$3" ;;
  *) die "usage: plan_check.sh check|hash|converged <topic> | topic <topic> planning|delivery" ;;
esac
