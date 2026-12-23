#!/usr/bin/env bash
# dispatch.sh — send one of planning's independent sessions and wait for it
# (protocol.md, "Sessions").
#
#   dispatch.sh <topic> verify <fact id>...    a verifier re-runs those facts' evidence
#   dispatch.sh <topic> review <lens>          meta | red | arch; in an amendment: diff
#   dispatch.sh <topic> reread <lens>          a fresh session judges that lens's blocking findings
#   dispatch.sh <topic> execution              the execution read
#
# Each session is fresh, runs through the runner on the backend topic.kv gives
# its role, and gets one input: the kind's prompt from prompts/, with its
# slots filled and nothing of the author's reasoning. Its directory is
# <topic>/planning/sessions/<kind>[-<lens>]-<n>; dispatch.kv there records
# what was asked, the hash of the plan it read, the project's rules and gates,
# and which attempt it was; an execution read's `assigned` lists the slices it
# walks. A step that fails is run again in a fresh session, three times at most.
# Exit: 0 the session did its step · 1 it failed three times · 3 handed back
# (the last line says how; `runner/run.sh wait <session>` takes it up) ·
# 4 the session answered status=blocked: it could not do its work, and says
# why in its directory · 2 refused.
set -uo pipefail
export LC_ALL=C
PROG=dispatch
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib.sh"
RUN="$WF_ROOT/runner/run.sh"

usage="usage: dispatch.sh <topic> verify <fact id>... | review <lens> | reread <lens> | execution"
[ $# -ge 2 ] || die "$usage"
for t in git tmux perl; do command -v "$t" > /dev/null || die "$t is not installed"; done
TOPIC=$(topic_dir "$1") || exit 2; KIND=$2; shift 2
LENS=""; ROLE=""
case $KIND in
  verify)    [ $# -ge 1 ] || die "$usage"; ROLE=verifier ;;
  review|reread) [ $# -eq 1 ] || die "$usage"; LENS=$1 ;;
  execution) [ $# -eq 0 ] || die "$usage"; ROLE=execution ;;
  *) die "$usage" ;;
esac
# this also requires every role planning dispatches to be configured whole
out=$(bash "$WF_ROOT/contract/plan_check.sh" topic "$TOPIC" planning 2>&1) || { printf '%s\n' "$out" >&2; exit 2; }
kv_load "$TOPIC/topic.kv"
amendment
records_init
if [ -n "$LENS" ]; then
  if [ -n "$AMEND" ]; then [ "$LENS" = diff ] || die "in an amendment the one lens is diff"; ROLE=meta
  else case $LENS in meta|red|arch) ROLE=$LENS ;; *) die "the lenses are meta, red and arch" ;; esac; fi
fi
[ -d "$TOPIC/plan" ] || die "no plan directory: $TOPIC/plan"
HASH=$(plan_hash "$TOPIC/plan") || die "cannot hash $TOPIC/plan"

# the session works in a review checkout of the product repository; nothing
# is sent while a pin does not hold (protocol.md, "Sessions"). In an amendment
# it works where the topic branch stands, and nothing is sent until a pin
# stands there: the pin tip once the branch has commits of its own, a pin on
# the target's side while it has none ("Amendment")
CWD=""; PINS=""; REPO_DIR=$(common_dir "${KV[repo]}")
while IFS=$'\t' read -r name path sha; do
  [ "$(git -C "$path" rev-parse HEAD 2>/dev/null)" = "$sha" ] && git_clean "$path" --tracked \
    || die "pin $name: its checkout $path is not at $sha or has changed tracked files; put it back first"
  mark=""
  if [ -z "$CWD" ] && [ "$(common_dir "$path")" = "$REPO_DIR" ]; then
    if [ -z "$AMEND" ]; then CWD=$path
    elif [ "$sha" = "$TIP" ] && { [ "$name" = tip ] || [ "$TIP" = "$BASE" ]; }; then
      CWD=$path; mark=", the topic branch as it stands: what is not yet built starts from this code"
    fi
  fi
  PINS+="$name: $path at $sha$mark"$'\n'
done < <([ -f "$TOPIC/plan/pins" ] && rows_good "$TOPIC/plan/pins" 3)
[ -n "$CWD" ] || [ -z "$AMEND" ] || [ "$TIP" != "$BASE" ] || die "no pin of the product repository stands at $TIP, where the topic branch stands: move the pin there (contract/anchor.sh repin)"
[ -n "$CWD" ] || [ -z "$AMEND" ] || die "the pin tip does not stand at $TIP, where the topic branch stands: record a review checkout of the product repository there as the pin tip (contract/anchor.sh pin), or move the pin there (anchor.sh repin)"
[ -n "$CWD" ] || die "no pin is a checkout of the product repository; record one with contract/anchor.sh pin"

declare -A SLOT=(
  [TOPIC]=$TOPIC [PLAN]=$TOPIC/plan [HASH]=$HASH [PINS]=${PINS%$'\n'} [CONTRACT]=$WF_ROOT/contract/PLAN.md
  [FACTS]=$TOPIC/planning/facts.md [DESIGN]=$TOPIC/planning/design.md [DECISIONS]=$TOPIC/planning/decisions.md
  [RESPONSES]=$TOPIC/planning/responses [LENS]=$LENS [SESSION]=""
  [MAX_COMMITS]=${KV[slice.max_commits]:-8} [MAX_LINES]=${KV[slice.max_diff_lines]:-2500} [MAX_FILES]=${KV[slice.max_files]:-30}
  [RULES]=${KV[rules]:-"(the project declares none)"}
)
[ -z "$LENS" ] || SLOT[NEXT]=$(next_number "$LENS")
PROMPT="$HERE/prompts/$KIND.md"; ASSIGNED=""
case $KIND in
  verify)
    fps=$(fact_fps "$TOPIC") || die "cannot make a temporary directory"
    for id in "$@"; do
      fp=$(awk -F'\t' -v x="$id" '$1 == (x "") { print $2; exit }' <<< "$fps")
      [ -n "$fp" ] || die "planning/facts.md has no row $id"
      [ "$fp" != - ] || die "fact $id lists an anchor that is not registered or cannot be read"
      ASSIGNED+="$id"$'\t'"$fp"$'\n'
    done
    SLOT[ROWS]="$*" ;;
  review)
    PROMPT="$HERE/prompts/review-$LENS.md"
    if [ -n "$AMEND" ]; then
      SLOT[OLD]="$TOPIC/planning/converged"
      [ -d "${SLOT[OLD]}" ] || die "there is no copy of the plan that converged: ${SLOT[OLD]}"
      SLOT[AMEND]=$TOPIC/plan.amend
    fi ;;
  reread)
    # what the lens last read, and its findings that block or cannot be read
    last=$({ sessions review "$LENS"; sessions reread "$LENS"; } | while IFS= read -r d; do
             printf '%s\t%s\n' "$(kvf "$d/dispatch.kv" t)" "$d"; done | sort -t "$(printf '\t')" -k1,1n | tail -1 | cut -f2)
    [ -n "$last" ] || die "the $LENS lens has no review to re-read from"
    SLOT[BASELINE]="$last/plan.read"
    case $LENS in                                  # the part of the plan the lens answers for
      meta) SLOT[OWNS]="\`context.md\`"
            SLOT[SOURCES]="; the design, ${SLOT[DESIGN]}, to check the owner's words, forks or shared understanding" ;;
      arch) SLOT[OWNS]="\`invariants.md\`, \`order\`, frozen files under \`plan/\`, each slice's header but its estimates, and slices added or removed"
            SLOT[SOURCES]="" ;;
      diff) SLOT[OWNS]="the whole plan"
            SLOT[SOURCES]="; why the plan was handed back, $TOPIC/plan.amend" ;;
      *)    SLOT[OWNS]="nothing: this lens answers for no part of the plan"
            SLOT[SOURCES]="" ;;
    esac
    list=""                                        # those still open: a closed one is not judged again
    while IFS=$'\t' read -r id state d why; do
      [ -n "$id" ] && [ "$state" != note ] && ! closed_by "$LENS" "$id" || continue
      f="$d/findings/$id.md"; [ -f "$f" ] || f="$d/result.kv, the line finding.$id"
      list+="$f${why:+  (as written it cannot be read: $why; it counts as blocking)}"$'\n'
    done < <(findings "$LENS")
    list=${list%$'\n'}
    SLOT[FINDINGS]=${list:-"(none: you are here because the plan changed in a part you answer for)"} ;;
  execution)
    # the slices, in order, with no verdict: no sound read of their present inputs;
    # in an amendment, of those not completed
    walks_init; [ -n "$INPUTS" ] || die "the project's rules file cannot be read: ${KV[rules]}"
    while IFS= read -r id || [ -n "$id" ]; do
      case " $DONE " in *" $id "*) continue ;; esac
      [ -z "$id" ] || [ -n "$(verdict "$id")" ] || ASSIGNED+="$id"$'\n'
    done < "$TOPIC/plan/order"
    [ -n "$ASSIGNED" ] || die "every slice has an execution read of its present inputs"
    SLOT[SLICES]=${ASSIGNED%$'\n'}
    # a slice walked before: the copy of the plan its last sound walk read, or, the rules or
    # gates changed since, a walk of it whole; and the gaps that walk filed under it
    earlier=""
    while IFS= read -r id; do
      last=""; while IFS= read -r d; do [ -n "$d" ] && [[ ${W_HAS[$d]} == *$'\n'"$id"$'\n'* ]] && [ -n "${W_READ[$d]:-}" ] && last=$d; done <<< "$WALKS"
      [ -n "$last" ] || continue
      if [ "$(sed -n 's/^inputs=//p' "$last/dispatch.kv")" = "$INPUTS" ]; then earlier+="- $id: compare with $last/plan.read"$'\n'
      else earlier+="- $id: walk it whole: the project's rules or gates changed since its last walk"$'\n'; fi
      for f in "$last"/gaps/*; do [ -e "$f" ] || continue; gap_slice "$f"; [ "$REPLY" != "$id" ] || earlier+="  - $f"$'\n'; done
    done <<< "${ASSIGNED%$'\n'}"
    SLOT[EARLIER]=${earlier:-"(none: each is walked for the first time)"}; SLOT[EARLIER]=${SLOT[EARLIER]%$'\n'}
    gates=""; for k in "${KV_ORDER[@]}"; do case $k in gate.*) gates+="$k: ${KV[$k]}"$'\n' ;; esac; done
    SLOT[GATES]=${gates:-"(the project declares none)"}; SLOT[GATES]=${SLOT[GATES]%$'\n'} ;;
esac
[ -f "$PROMPT" ] || die "no prompt for this kind: $PROMPT"

# The prompt, with the text every finding is written by put in its place.
# Every slot it names must be one this kind fills; the values themselves are
# the project's and the topic's text and may hold braces of their own, so
# they are put in by one pass that never reads what it put in.
TEMPLATE=$(cat "$PROMPT") || die "cannot read $PROMPT"
TEMPLATE=${TEMPLATE//"{FINDINGS_FORM}"/"$(cat "$HERE/prompts/findings-form.md")"}
left=""; for k in $(grep -oE '\{[A-Z_]+\}' <<< "$TEMPLATE" | tr -d '{}' | sort -u); do [ -n "${SLOT[$k]+x}" ] || left+=" {$k}"; done
[ -z "$left" ] || die "$PROMPT names a slot that is not filled for $KIND:$left"
render() { # -> the prompt with the slots filled
  local k; local -a env=()
  for k in "${!SLOT[@]}"; do env+=("SLOT_$k=${SLOT[$k]}"); done
  printf '%s\n' "$TEMPLATE" | env "${env[@]}" perl -0777 -pe 's/\{([A-Z_]+)\}/exists $ENV{"SLOT_$1"} ? $ENV{"SLOT_$1"} : "{$1}"/ge'
}

BASE="$TOPIC/planning/sessions/$KIND${LENS:+-$LENS}"
mkdir -p "$TOPIC/planning/sessions" || die "cannot create $TOPIC/planning/sessions"
TMP=$(mktemp "${TMPDIR:-/tmp}/dispatch.XXXXXX") || die "cannot make a temporary file"
trap 'rm -f "$TMP"' EXIT

attempt=0
while [ "$attempt" -lt 3 ]; do
  attempt=$((attempt + 1))
  # perl's mkdir is the system call, which refuses a name another dispatch has just taken; a host's mkdir may not
  n=1; while ! perl -e 'exit !mkdir $ARGV[0]' "$BASE-$n"; do n=$((n + 1)); [ "$n" -lt 1000 ] || die "cannot create a session directory under $TOPIC/planning/sessions"; done
  DIR="$BASE-$n"; SLOT[SESSION]=$DIR
  [ "$KIND" = verify ] || cp -R "$TOPIC/plan" "$DIR/plan.read" || die "cannot keep a copy of the plan in $DIR"   # what the session read
  render > "$TMP" || die "cannot fill $PROMPT"
  printf 'kind=%s\nlens=%s\nplan=%s\nt=%s\nattempt=%s\ninputs=%s\n' "$KIND" "$LENS" "$HASH" "$(date +%s)" "$attempt" "$(topic_inputs)" > "$DIR/dispatch.kv" || die "cannot write $DIR/dispatch.kv"
  [ -z "$ASSIGNED" ] || printf '%s' "$ASSIGNED" > "$DIR/assigned" || die "cannot write $DIR/assigned"
  echo "$PROG: $DIR started"
  out=$(bash "$RUN" start "$DIR" --topic "$TOPIC" --role "$ROLE" --backend "${KV[$ROLE.backend]}" --model "${KV[$ROLE.model]}" \
        --effort "${KV[$ROLE.effort]}" --cwd "$CWD" --input "$TMP" ${KV[notify.cmd]:+--notify "${KV[notify.cmd]}"} 2>&1); rc=$?
  last=$(tail -1 <<< "$out")
  case $rc:$last in
    0:*)
      bash "$RUN" stop "$DIR" > /dev/null 2>&1
      st=$(kvf "$DIR/result.kv" status)
      if [ "$st" = "done" ]; then echo "$PROG: $DIR done"; exit 0; fi
      echo "$PROG: $DIR answered status=${st:-nothing}: it could not do its work; what it wrote is in that directory"; exit 4 ;;
    1:failed*)  echo "$PROG: $DIR $last" ;;
    1:*)        echo "$PROG: $DIR handed back: $last"; exit 3 ;;
    *)          printf '%s\n' "$out" >&2; exit 2 ;;
  esac
done
echo "$PROG: the step failed three times; the last session is $DIR"
exit 1
