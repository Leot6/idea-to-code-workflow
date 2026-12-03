#!/usr/bin/env bash
# converge_check.sh — the convergence gate (protocol.md, "Converge").
#
#   converge_check.sh <topic>                  print what is open and the five readings
#   converge_check.sh <topic> report           print the parts of the owner's report a
#                                              program can derive
#
# Exit: 0 every reading is 0 · 1 something is open · 2 refused or unreadable.
set -uo pipefail
export LC_ALL=C
PROG=converge_check
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

N=0
open() { echo "$PROG: $READING: $*"; N=$((N + 1)); }
odd() { # <file> <letter> <what> : every row of that letter a program cannot read
  local x
  while IFS= read -r x; do [ -z "$x" ] || open "$(basename "$1") line ${x%%:*} is a $3 row a program cannot read: its first cell must be the id alone"; done < <(odd_rows "$1" "$2")
}

facts_reading() {
  local f="$TOPIC/planning/facts.md" row id fp d a v ok bad out rc commit
  READING=facts; N=0
  [ -f "$f" ] || open "there is no planning/facts.md"
  odd "$f" F fact
  while IFS= read -r id; do [ -z "$id" ] || open "fact $id is listed more than once"; done \
    < <(rows "$f" F | while IFS= read -r row; do row_id "$row"; done | sort | uniq -d)
  while IFS= read -r row; do
    [ -n "$row" ] || continue
    id=$(row_id "$row")
    fp=$(fact_fp "$TOPIC" "$row") || { open "fact $id lists an anchor that is not registered or cannot be read"; continue; }
    ok=""; bad=""
    for d in "$TOPIC"/planning/sessions/*/; do
      d=${d%/}; [ "$(kvf "$d/dispatch.kv" kind)" = verify ] && ses_valid "$d" || continue
      a=$(awk -F'\t' -v x="$id" '$1 == (x "") { print $2; exit }' "$d/assigned" 2>/dev/null)
      [ "$a" = "$fp" ] || continue
      v=$(kvf "$d/result.kv" "$id")
      case $v in verified) ok=1 ;; disputed) bad=$d ;; esac
    done
    if [ -n "$bad" ]; then open "fact $id is disputed at its present text ($bad)"
    elif [ -z "$ok" ]; then open "fact $id is not verified at its present text"; fi
  done < <(rows "$f" F)
  if [ -n "$AMEND" ]; then commit=$(hdr "$TOPIC/plan.amend" base | sed -n 1p)
  else commit=$(git -C "${KV[repo]}" rev-parse -q --verify "${KV[target]}^{commit}" 2>/dev/null); fi
  if [ -z "$commit" ]; then open "the commit to check the anchors against cannot be read"
  elif [ -f "$TOPIC/plan/anchors" ]; then
    out=$(bash "$WF_ROOT/contract/anchor.sh" check "$TOPIC" "$commit" 2>&1); rc=$?
    case $rc in
      0) ;;
      1) while IFS= read -r a; do open "$a"; done < <(grep -E '^anchor: [^ ]+ (changed|missing) ' <<< "$out" | sed 's/^anchor: /anchor /') ;;
      *) open "the anchors could not be checked: $(tail -1 <<< "$out")" ;;
    esac
  fi
  FACTS=$N
}

decisions_reading() {
  local row id v f="$TOPIC/planning/decisions.md" g="$TOPIC/planning/design.md"
  READING=decisions; N=0
  odd "$f" D decision
  while IFS= read -r id; do [ -z "$id" ] || open "decision $id is listed more than once"; done \
    < <(rows "$f" D | while IFS= read -r row; do row_id "$row"; done | sort | uniq -d)
  while IFS= read -r row; do
    [ -n "$row" ] || continue
    id=$(row_id "$row"); v=$(row_end "$row" 1)
    case $v in
      signed) ;;
      proposed) open "decision $id is not signed" ;;
      *) open "decision $id: its last cell is neither proposed nor signed" ;;
    esac
  done < <(rows "$f" D)
  [ -f "$g" ] || open "there is no planning/design.md"
  odd "$g" K fork
  while IFS= read -r row; do
    [ -n "$row" ] || continue
    id=$(row_id "$row"); v=$(row_end "$row" 1)
    if blank "$v"; then open "fork $id has no conclusion"
    elif [ "$v" = default ]; then :
    elif [[ $v =~ ^D-[0-9]+$ ]]; then decision_signed "$TOPIC" "$v" || open "fork $id rests on $v, which is not a signed decision"
    elif [[ $v =~ ^F-[0-9]+$ ]]; then row_of "$TOPIC/planning/facts.md" F "$v" > /dev/null || open "fork $id rests on $v, which is not a fact"
    else open "fork $id: its conclusion is not a fact, a decision or default"; fi
  done < <(rows "$g" K)
  DECISIONS=$N
}

structure_reading() {
  local out rc id f lines n total cap maxc maxl c pos=0 done_ids base
  READING=structure; N=0
  out=$(bash "$WF_ROOT/contract/plan_check.sh" check "$TOPIC" 2>&1); rc=$?
  if [ "$rc" -ne 0 ]; then
    n=0; while IFS= read -r f; do [[ $f == *"does not hold"* ]] && continue; n=$((n + 1)); open "${f#plan_check: }"; done <<< "$out"
    [ "$n" -gt 0 ] || open "plan_check.sh check failed"
  fi
  # a converged plan changes only as an amendment
  if [ -z "$AMEND" ] && [ -f "$TOPIC/plan.converged" ] && [ "$(hdr "$TOPIC/plan.converged" hash | sed -n 1p)" != "$HASH" ]; then
    open "the plan changed after it converged and there is no plan.amend: a converged plan changes only as an amendment"
  fi
  cap=${KV[cap.commit_lines]:-}; maxc=${KV[slice.max_commits]:-8}; maxl=${KV[slice.max_diff_lines]:-2500}
  [ ! -f "$TOPIC/plan/order" ] || while IFS= read -r id || [ -n "$id" ]; do
    f="$TOPIC/plan/slices/$id.md"; [ -f "$f" ] || continue
    c=$maxc; lines=$maxl
    if [ "$(hdr "$f" risk | sed -n 1p)" = high ]; then c=$((maxc / 2)); lines=$((maxl / 2)); fi
    n=0; total=0
    while IFS= read -r out; do
      out=${out%%[!0-9]*}; [ -n "$out" ] || continue
      n=$((n + 1)); total=$((total + out))
      [ -z "$cap" ] || [ "$out" -le "$cap" ] || open "slice $id: commit $n is estimated at $out lines, over the project's $cap"
    done < <(hdr "$f" commit)
    [ "$n" -le "$c" ] || open "slice $id: $n commits, over the limit of $c"
    [ "$total" -le "$lines" ] || open "slice $id: $total estimated lines, over the limit of $lines"
  done < "$TOPIC/plan/order"
  if [ -n "$AMEND" ]; then
    # what delivery completed may not change, and stays first
    base="$TOPIC/planning/converged"
    read -ra done_ids <<< "$(hdr "$TOPIC/plan.amend" 'done' | sed -n 1p)"
    [ "${#done_ids[@]}" -eq 0 ] || [ -d "$base" ] || open "there is no copy of the plan that converged, so the completed slices cannot be compared"
    for id in "${done_ids[@]}"; do
      pos=$((pos + 1))
      [ "$(sed -n "${pos}p" "$TOPIC/plan/order" 2>/dev/null)" = "$id" ] || open "completed slice $id is not at position $pos of order"
      [ ! -d "$base" ] || cmp -s "$base/slices/$id.md" "$TOPIC/plan/slices/$id.md" || open "completed slice $id was changed"
    done
    # the slice under way has its commits on the branch: next, or dropped
    id=$(hdr "$TOPIC/plan.amend" open | sed -n 1p)
    [ -z "$id" ] || ! grep -qxF -- "$id" "$TOPIC/plan/order" || [ "$(sed -n "$((pos + 1))p" "$TOPIC/plan/order")" = "$id" ] \
      || open "slice $id was under way and its commits are on the branch: it comes next after the completed slices"
  fi
  STRUCTURE=$N
}

# owned_changed <lens> <copy the lens last read> -> rc 0 when a part that
# lens answers for differs between that copy and the plan
owned_header() { header "$1" 2>/dev/null | sed -E 's/^(commit:[[:space:]]*)[0-9]+/\1/'; }   # <slice file>: its header but the estimates, which the structure reading checks
owned_changed() {
  local old=$2 new="$TOPIC/plan" f
  case $1 in
    meta) ! cmp -s "$old/context.md" "$new/context.md" ;;
    arch)
      cmp -s "$old/invariants.md" "$new/invariants.md" && cmp -s "$old/order" "$new/order" || return 0
      for f in "$new"/slices/*.md; do
        [ -e "$f" ] || continue
        [ "$(owned_header "$f")" = "$(owned_header "$old/slices/$(basename "$f")")" ] || return 0
      done
      return 1 ;;
    *) return 0 ;;                                   # the amendment's reviewer answers for all of it
  esac
}

# merged <lens> -> one line per finding id, "<id>\t<state>\t<session dir>\t<why>":
# the most cautious of its instances (cannot be read, then blocking, then note)
merged() {
  findings "$TOPIC" "$1" | awk -F'\t' '
    { r = ($2 == "unreadable") ? 3 : ($2 == "blocking") ? 2 : 1
      if (!($1 in rank) || r > rank[$1]) { rank[$1] = r; line[$1] = $0 } }
    END { for (id in line) print line[id] }' | sort
}

LENSES="meta red arch"
review_reading() {
  local lens id state d why last h
  READING=review; N=0
  for lens in $LENSES; do
    [ -n "$(sessions "$TOPIC" review "$lens")" ] || { open "there is no result from the $lens review"; continue; }
    while IFS=$'\t' read -r id state d why; do
      [ -n "$id" ] && [ "$state" != note ] || continue
      closed_by "$lens" "$id" > /dev/null && continue
      if [ "$state" = blocking ]; then open "blocking finding $id is not closed: neither a re-read of this plan nor a signed decision says so"
      else open "finding $id of $(basename "$d") cannot be read as written ($why); it counts as blocking and is not closed"; fi
    done < <(merged "$lens")
    [ "$lens" != red ] || continue                   # red answers for no part of the plan
    last=$({ sessions "$TOPIC" review "$lens"; sessions "$TOPIC" reread "$lens"; } | while IFS= read -r d; do
             printf '%s\t%s\n' "$(kvf "$d/dispatch.kv" t)" "$d"; done | sort -t "$(printf '\t')" -k1,1n | tail -1 | cut -f2)
    h=$(kvf "$last/dispatch.kv" plan)
    [ "$h" != "$HASH" ] || continue
    if [ ! -d "$last/plan.read" ]; then open "there is no copy of the plan the $lens lens last read"
    elif owned_changed "$lens" "$last/plan.read"; then open "the plan changed in a part the $lens lens answers for, and it has not re-read this plan"; fi
  done
  REVIEW=$N
}

executable_reading() {
  local id d n
  READING=executable; N=0; walks_init
  while IFS= read -r id || [ -n "$id" ]; do
    [ -n "$id" ] || continue
    case " $DONE " in *" $id "*) continue ;; esac
    d=$(verdict "$id"); [ -n "$d" ] || { open "slice $id has no execution read of its present inputs"; continue; }
    n=$(open_gaps "$id" "$d" | grep -c .)
    [ "$n" -eq 0 ] || { N=$((N + n)); echo "$PROG: executable: slice $id: $n gap(s) at its present inputs"; }
  done < "$TOPIC/plan/order"
  EXECUTABLE=$N
}

# rounds -> how many closing rounds ran (protocol.md, "The closing round")
rounds() {
  local l d reviewed
  reviewed=$(for l in $LENSES; do sessions "$TOPIC" review "$l"; done | while IFS= read -r d; do kvf "$d/dispatch.kv" plan; done)
  { for l in $LENSES; do sessions "$TOPIC" reread "$l"; done; sessions "$TOPIC" execution; } \
    | while IFS= read -r d; do kvf "$d/dispatch.kv" plan; done | sort -u | grep -vxF -- "$reviewed" | grep -c .
}

# instances <lens> <finding id> -> one line per session that raised it, with
# the title it gave: a decision that accepts the id accepts each of them
instances() {
  local _x d why f
  findings "$TOPIC" "$1" | awk -F'\t' -v x="$2" '$1 == (x "")' | while IFS=$'\t' read -r _x _x d why; do
    f="$d/findings/$2.md"
    echo "    $(basename "$d"): $( [ -f "$f" ] && hdr "$f" title | sed -n 1p )${why:+  (cannot be read as written: $why)}"
  done
}

report() {
  local row lens id state d why how
  echo "plan $HASH"
  [ ! -f "$TOPIC/plan/pins" ] || rows_good "$TOPIC/plan/pins" 3 | awk -F'\t' '{ print "pin " $1 " " $3 }'
  echo; echo "signed decisions"
  while IFS= read -r row; do [ "$(row_end "$row" 1)" = signed ] && printf '  %s\n' "$row"; done < <(rows "$TOPIC/planning/decisions.md" D)
  echo; echo "each lens"
  for lens in $LENSES; do
    d=$(sessions "$TOPIC" review "$lens" | tail -1)
    if [ -n "$d" ]; then echo "  $lens: read to the end ($(basename "$d"))"; else echo "  $lens: NO RESULT"; fi
  done
  walks_init
  while IFS= read -r id; do
    [ -n "$id" ] || continue
    case " $DONE " in *" $id "*) echo "  execution read of slice $id: none, it was completed before the plan came back"; continue ;; esac
    d=$(verdict "$id")
    if [ -n "$d" ]; then echo "  execution read of slice $id: $(basename "$d"), gaps $(open_gaps "$id" "$d" | grep -c .)"
    else echo "  execution read of slice $id: NO RESULT"; fi
  done < "$TOPIC/plan/order"
  echo; echo "blocking findings and how each was closed: fixed, refuted, or accepted by a decision; about: the plan files a closing re-read had to see unchanged"
  for lens in $LENSES; do
    while IFS=$'\t' read -r id state d why; do
      [ -n "$id" ] && [ "$state" != note ] || continue
      how=$(closed_by "$lens" "$id") || how="OPEN"
      echo "  $id  $how  (about: $(about_of "$lens" "$id" | sed 's/ $//; s/^$/the whole plan/'))"; instances "$lens" "$id"
    done < <(merged "$lens")
  done
  echo; echo "notes (titles only)"
  for lens in $LENSES; do
    while IFS=$'\t' read -r id state d why; do
      [ "$state" = note ] || continue
      echo "  $id"; instances "$lens" "$id"
    done < <(merged "$lens")
  done
  echo; echo "left open on purpose, each with the default the implementer follows: strike what you do not accept"
  while IFS= read -r id; do
    [ -z "$id" ] || known_open "$TOPIC/plan/slices/$id.md" | sed -n '/^## /d; /[^[:space:]]/s/^/  '"$id"': /p'
  done < "$TOPIC/plan/order"
}

usage="usage: converge_check.sh <topic> [report]"
[ $# -ge 1 ] || die "$usage"
case ${2:-} in '') [ $# -eq 1 ] ;; report) [ $# -eq 2 ] ;; *) false ;; esac || die "$usage"
plan_of "$1"
[ -f "$TOPIC/topic.kv" ] || die "no topic.kv in $TOPIC"
kv_load "$TOPIC/topic.kv"
[ -n "${KV[repo]:-}" ] && [ -n "${KV[target]:-}" ] || die "topic.kv does not name the repository and the target branch"
HASH=$(plan_hash "$TOPIC/plan") || die "cannot hash $TOPIC/plan"
amendment
[ -z "$AMEND" ] || LENSES=diff                    # its one reviewer reads the difference
if [ "${2:-}" = report ]; then report; exit 0; fi
# signed, and not handed back since: it reads as it was signed, not against
# the reviews of a plan it amended
if [ -z "$AMEND" ] && [ "$(hdr "$TOPIC/plan.converged" hash 2>/dev/null | sed -n 1p)" = "$HASH" ]; then
  printf 'facts=0\ndecisions=0\nstructure=0\nreview=0\nexecutable=0\n'
  echo "$PROG: plan $HASH converged: $(hdr "$TOPIC/plan.converged" signed | sed -n 1p)"; exit 0
fi
facts_reading; decisions_reading; structure_reading; review_reading; executable_reading
printf 'facts=%s\ndecisions=%s\nstructure=%s\nreview=%s\nexecutable=%s\n' "$FACTS" "$DECISIONS" "$STRUCTURE" "$REVIEW" "$EXECUTABLE"
echo "rounds=$(rounds)"
if [ $((FACTS + DECISIONS + STRUCTURE + REVIEW + EXECUTABLE)) -eq 0 ]; then
  echo "$PROG: every reading is 0: plan $HASH can go to the owner"; exit 0
fi
echo "$PROG: plan $HASH cannot converge yet"; exit 1
