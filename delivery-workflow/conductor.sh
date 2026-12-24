#!/usr/bin/env bash
# conductor.sh — drives one topic's delivery: the start check, each slice in
# the plan's order, then the landing up to the owner's approval
# (protocol.md). supervise.sh starts it and starts it again after a crash.
#
#   conductor.sh <topic>
#
# Where it stands it reads from the ledger and from git, never from a state
# file of its own, so a restart continues at the first step not yet recorded.
# Exit: 0 the topic waits for the owner's approval, or has landed · 20 parked
# (delivery/park says why) · 30 its own files cannot be written · other: crash.
set -uo pipefail
export LC_ALL=C
PROG=conductor
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib.sh"
RUN="$WF_ROOT/runner/run.sh"

[ $# -eq 1 ] || die "usage: conductor.sh <topic>"
TOPIC=$(topic_dir "$1") || exit 2
D="$TOPIC/delivery"
snapshot "$TOPIC"
CO=${KV[checkout]:-${KV[repo]}-$(basename "$TOPIC")}
PLAN=$(plan_hash "$TOPIC/plan") || die "cannot hash $TOPIC/plan"
SLICE=""; STEP=""; BASE=""; ONTO=""; BEFORE=""; OLD_BASE=""; SUBJECTS=""; LOG=""; SPEC=""

# --- sessions ---------------------------------------------------------------

# render <prompt> <session dir> <SLOT=value>...: the prompt, with the form
# findings are written in put in its place, and its slots filled in one pass
# that never reads what it put in. A slot nothing fills is the workflow's own
# fault: the conductor stops rather than send it.
render() {
  local p="$HERE/prompts/$1.md" dir=$2 kv; local -a env=("SLOT_SESSION=$dir" "FORM=$HERE/prompts/findings-form.md"); shift 2
  for kv in "$@"; do env+=("SLOT_$kv"); done
  env "${env[@]}" perl -0777 -e '
    open my $f, "<", $ENV{FORM} or die "no findings form\n"; local $/; my $form = <$f>; my $t = <STDIN>;
    $t =~ s/\{FINDINGS_FORM\}/$form/g;
    my @left = grep { !exists $ENV{"SLOT_$_"} } ($t =~ /\{([A-Z_]+)\}/g);
    die "the prompt names slots nothing fills: @left\n" if @left;
    $t =~ s/\{([A-Z_]+)\}/$ENV{"SLOT_$1"}/ge; print $t' < "$p"
}
new_dir() { local n=1; while complete "$D/ledger.tsv" | grep -F $'\tdir='"$SLICE-$1-$n"$'\t' > /dev/null; do n=$((n + 1)); done; echo "$D/sessions/$SLICE-$1-$n"; }   # a directory no row names: a step's input made in it was never sent

# step <start|continue|wait> <role> <session dir> [<input file> [<key=value>...]]:
# one step through the runner; sets OUTCOME. The ledger gets a row when the
# step begins, with the fields given (input=, op=, attempt=) and the runner's
# number for a step sent, and one when it ends, with how long it waited out a
# quota limit. A step handed back parks the topic with the session kept.
# SENT=1: its begin row is written already; ENDED=1: the runner ended it too.
step() {
  local how=$1 role=$2 dir=$3 input=${4:-} rc=0 waited reason kv n=1; local -a a=() what=("${@:5}") op=()
  case $how in
    start) a=(start "$dir" --topic "$TOPIC" --role "$role" --backend "$(role_kv "$SLICE" "$role" backend)"
              --model "$(role_kv "$SLICE" "$role" model)" --effort "$(role_kv "$SLICE" "$role" effort)"
              --cwd "$CO" --input "$input" ${KV[notify.cmd]:+--notify "${KV[notify.cmd]}"}) ;;
    continue) n=$(( $(kvf "$dir/session.kv" step) + 1 )); a=(continue "$dir" --input "$input") ;;
    wait) n=""; a=(wait "$dir") ;;
  esac
  for kv in "${what[@]}"; do case $kv in op=*) op=("$kv") ;; esac; done
  [ -n "${SENT:-}" ] || ledger session "$SLICE" "role=$role" "dir=$(basename "$dir")" "how=$how" "${what[@]}" ${n:+"step=$n"} "outcome=running"
  [ -n "${ENDED:-}" ] || { bash "$RUN" "${a[@]}" > "$dir.log" 2>&1; rc=$?; }
  if [ "${ENDED:-}" = failed ]; then
    OUTCOME=failed; waited=0; reason=""
  else
    OUTCOME=$(kvf "$dir/outcome.kv" status); waited=$(kvf "$dir/outcome.kv" waited); reason=$(kvf "$dir/outcome.kv" reason)
    # refused: outcome.kv is an earlier step's, unless a wait finds the step N it took up ended meanwhile; a wait refused otherwise leaves its step open
    [ "$rc" -ne 2 ] || { [ "$how" = wait ] && [ "$(kvf "$dir/outcome.kv" step)" = "${N:-}" ]; } \
      || { [ "$how" != wait ] || park session_unreadable "the runner would not wait on $(basename "$dir") (see $dir.log): its step stays open for the next launch"; OUTCOME=refused; waited=0; reason=""; }
    # handed back, then ended by hand: nobody can take the step up, so it is done again in a fresh session
    [ -z "${ENDED:-}" ] || case " $HANDED " in *" $OUTCOME "*) OUTCOME=failed; reason="" ;; esac
  fi
  ledger session "$SLICE" "role=$role" "dir=$(basename "$dir")" "how=$how" "${op[@]}" "outcome=${OUTCOME:-none}" "reason=$reason" "waited=${waited:-0}"
  case $OUTCOME in
    done|failed) ;;
    refused) [ "$how" != continue ] || return 0
             park session_unreadable "the runner refused the step for $(basename "$dir"): see $dir.log" ;;
    overloaded|operator|limit_unknown)
      park "$OUTCOME" "the $role's step was handed back ($OUTCOME); its session $(basename "$dir") is kept and the next launch takes it up" "$(kvf "$dir/outcome.kv" screen)" ;;
    *) park session_unreadable "the runner left no outcome for $(basename "$dir"): see $dir.log" ;;
  esac
}

# take_up: the step the last conductor left open (fold's open), as the
# runner's records of its session show it: at work or handed back, it is
# waited on; ended, its end row is written as it ended (a handed-back or
# outcome-less step ended by hand becomes failed); never sent, it is sent
# now, under its begin row, with the input it was given
end_ses() { [ ! -f "$1/session.kv" ] || [ "$(kvf "$1/session.kv" state)" = ended ] || bash "$RUN" stop "$1" > /dev/null 2>&1 || park session_unreadable "cannot end session $(basename "$1")"; }
take_up() {
  local o d op in ENDED=""; fold_load; o=${F[open]}; [ -n "$o" ] || return 0
  d="$D/sessions/$(field "$o" dir)"; op=$(field "$o" op); in="$d.${op/:/.}"; [ "$(field "$o" how)" != start ] || in="$d.input"; SLICE=$(cut -f3 <<< "$o")
  case $(kvf "$d/session.kv" state) in
    starting|running|waiting|held) N=$(field "$o" step) step wait "$(field "$o" role)" "$d" "" ${op:+"op=$op"} ;;
    ended) [ "$(kvf "$d/outcome.kv" step)" != "$(field "$o" step)" ] || ENDED=1
           [ -n "$ENDED" ] || [ "$(kvf "$d/session.kv" step)" != "$(field "$o" step)" ] || ENDED=failed
           SENT=1 step "$(field "$o" how)" "$(field "$o" role)" "$d" "$in" ${op:+"op=$op"} ;;
    *) [ "$(kvf "$d/outcome.kv" step)" != "$(field "$o" step)" ] || ENDED=1
       SENT=1 step "$(field "$o" how)" "$(field "$o" role)" "$d" "$in" ${op:+"op=$op"} ;;
  esac
  [ "$(field "$o" role)" != reviewer ] || end_ses "$d"   # a reviewer is sent nothing more: its sealed result is all that is read
  SLICE=""
}

# fresh <role> <prompt> <SLOT=value>...: the step in a fresh session, up to
# ATTEMPTS of them; sets SES, the one that did it. THEN, when set, is a file
# put after the prompt: a message meant for a session that is gone, of the
# kind THEN_KIND names.
fresh() {
  local role=$1 prompt=$2 a; local -a op=(); shift 2
  [ -z "${SEND_OP:-}" ] || op=("op=$SEND_OP")
  for ((a = 1; a <= ATTEMPTS; a++)); do
    stop_requested
    SES=$(new_dir "$role"); mkdir -p "$SES" || exit 30
    [ -z "${THEN_FROM:-}" ] || [ ! -s "$THEN_FROM/notes.md" ] || cp -f "$THEN_FROM/notes.md" "$SES/notes.md" || exit 30
    render "$prompt" "$SES" "$@" > "$SES.input" || exit 30
    [ -z "${THEN:-}" ] || { printf '\n'; SES="$SES" THEN_FROM="${THEN_FROM:-}" perl -pe 's/`\Q$ENV{THEN_FROM}\E\/(notes|question|amend)\.md`/`$ENV{SES}\/$1.md`/g if length $ENV{THEN_FROM}' "$THEN"; } >> "$SES.input" || exit 30
    step start "$role" "$SES" "$SES.input" "input=${THEN_KIND:-$prompt}" "attempt=$a" "${op[@]}"
    [ "$OUTCOME" = failed ] || return 0
  done
  park sessions_failed "$ATTEMPTS fresh $role sessions in a row failed; the last one's screen and pane log are in $(basename "$SES")" "$(kvf "$SES/outcome.kv" screen)"
}

# stop_requested: a stop, the plan handed back by the owner, or slices he has
# done again take effect before a step is prepared, never inside one: the step
# running when it came finishes, and nothing of the next is sent
stop_requested() {
  [ ! -e "$D/redo" ] || redo
  [ ! -e "$D/amend" ] || amend owner "the owner hands the plan back: $(cat "$D/amend")"
  [ ! -e "$TOPIC/plan.amend" ] || park plan_amend "the plan is handed back and waits for planning: $TOPIC/plan.amend"
  [ ! -e "$D/stop" ] || { rm -f "$D/stop"; park operator_stop "the operator asked the topic to stop"; }
}

# --- the start check ----------------------------------------------------------

# amend <cause> <why> [<row>...]: delivery hands the plan back; the row that records why, if any, follows the
# hand-back, so a conductor stopped between them parks for the hand-back it finds
amend() {
  local done_ids open_id
  fold_load; done_ids=${F[done]}; open_id=""
  # the first slice not done, when it has begun: its commits are on the branch
  [ "${F[next]}" = land ] || [ -z "${F[impl]}" ] || open_id=${F[next]}
  { printf 'cause: %s\nbase: %s\ntip: %s\ndone: %s\nopen: %s\n\nEvidence: %s\n\n%s\n' "$1" \
      "$(git -C "$CO" merge-base "${KV[target]}" HEAD 2>/dev/null)" "$(git -C "$CO" rev-parse HEAD 2>/dev/null)" "${done_ids% }" "$open_id" "$D/ledger.tsv" "$2"
  } > "$TOPIC/plan.amend.tmp" && mv "$TOPIC/plan.amend.tmp" "$TOPIC/plan.amend" || exit 30
  rm -f "$D/amend"                                 # an owner's hand-back still asked for is done too
  [ $# -lt 3 ] || ledger "${@:3}"
  park plan_amend "$2"
}

# redo: the owner has the slices from one on done again. The topic branch goes
# back to where the slice before it ended, what it held is kept under a ref
# that notes.md names with his words, their sessions end, and a conductor
# started afresh does them again under the plan as it is
redo() {
  local from prev tip head ref d
  from=$(hdr "$D/redo" from | sed -n 1p)
  prev=$(awk -v s="$from" '$0 == s { print p; f = 1; exit } { p = $0 } END { exit !f }' "$TOPIC/plan/order") \
    || park checkout_failed "slice $from, to be done again, is not in the plan's order"
  if [ -n "$prev" ]; then tip=$(rows_of slice_done "$prev" | tail -1 | cut -f4); else tip=$(rows_of start_check | tail -1 | cut -f4); fi
  for d in "$D"/sessions/*/; do [ -d "$d" ] || continue; end_ses "${d%/}"; done   # nothing writes into the checkout while it is set back
  clean "$TOPIC" "$CO" || park checkout_failed "the topic checkout holds changes or files no gate made; setting the slices from $from aside would lose them"
  # the branch as it was and the ref that keeps it, chosen once and written into the request: a conductor stopped on the way finds both
  head=$(hdr "$D/redo" head); ref=$(hdr "$D/redo" ref)
  [ -n "$tip" ] && git -C "$CO" merge-base --is-ancestor "$tip" "${head:-$(git -C "$CO" rev-parse HEAD)}" 2>/dev/null \
    || park checkout_failed "cannot set the slices from $from aside: ${tip:-nothing} is not an ancestor of ${head:-HEAD}"
  [ -n "$ref" ] || { { printf 'head: %s\nref: refs/set-aside/%s/%s.%s\n' "$(git -C "$CO" rev-parse HEAD)" "${KV[branch]}" "$(date +%s)" "$(rows_of redo | grep -c .)"
    cat "$D/redo"; } > "$D/redo.new" && mv -f "$D/redo.new" "$D/redo"; head=$(hdr "$D/redo" head); ref=$(hdr "$D/redo" ref); } || exit 30
  git -C "$CO" update-ref "$ref" "$head" && git -C "$CO" reset -q --hard "$tip" \
    || park checkout_failed "cannot set the slices from $from aside: ${tip:-nothing} is not where the slice before it ended"
  for d in $(awk -v s="$from" '$0 == s { f = 1 } f' "$TOPIC/plan/order"); do [ ! -e "$D/progress/$d.md" ] || mv "$D/progress/$d.md" "$D/progress/$d.${ref##*/}.md" || exit 30; done   # their progress goes aside with what they made
  # what the slices done again left for later ones goes with them
  [ ! -s "$D/notes.md" ] || { awk -v ids="$(awk -v s="$from" '$0 == s { f = 1 } f' "$TOPIC/plan/order" | tr '\n' ' ')" '
    BEGIN { n = split(ids, o, " "); for (i = 1; i <= n; i++) gone["## slice " o[i] ","] = 1 }
    /^## (slice [A-Za-z0-9_-]+, |the final gates. repair, |Done again from )/ { drop = (($1 " " $2 " " $3) in gone) || /^## the final/ }
    !drop' "$D/notes.md" > "$D/notes.md.tmp" && mv "$D/notes.md.tmp" "$D/notes.md"; } || exit 30
  grep -qF "kept at $ref:" "$D/notes.md" 2> /dev/null || { printf '\n## Done again from %s\n\n' "$from"; sed '1,/^$/d' "$D/redo"; printf '\nWhat was made before is kept at %s: take from it only what the plan or the words above ask for.\n' "$ref"; } >> "$D/notes.md"
  rows_of redo | grep -qF "kept=$ref" || ledger redo "$from" "from=$head" "kept=$ref" "$(sed '1,/^$/d' "$D/redo" | tr '\n' ' ' | head -c 2000)"
  rm -f "$D/park" "$D/park.screen" "$D/redo" 2> /dev/null; [ ! -e "$D/redo" ] || exit 30   # the request goes last, with the park its ruling answered: until it has, a conductor started again ends this redo
  exec bash "$HERE/conductor.sh" "$TOPIC"
}

# anchor_result <commit> [-]: keep the tool's output and status; a changed anchor
# (1) and an unreadable one (2) are different decisions for each caller. With -,
# what the target changed: the anchors of a pin on the topic branch are left out.
anchor_result() { ANCHOR_OUT=$(bash "$WF_ROOT/contract/anchor.sh" check "$TOPIC" "$@" 2>&1); ANCHOR_RC=$?; }
# prepare <checkout>: the project's prepare command, if it declares one, run
# there, and what it left recorded as leftovers. rc 1: either failed, $D/prepare.log says which
prepare() {
  [ -n "${KV[prepare]:-}" ] || return 0
  { ( cd "$1" && env -i HOME="$HOME" PATH="$PATH" bash -c "${KV[prepare]}" ) < /dev/null && leave "$TOPIC" "$1"; } > "$D/prepare.log" 2>&1
}
# temp_checkout <commit>: TMP, a temporary checkout of it beside the repository, prepared
temp_checkout() {
  TMP="${KV[repo]%/*}/$(check_name "$TOPIC")"
  git -C "${KV[repo]}" worktree remove --force "$TMP" 2>/dev/null   # one a conductor stopped in the middle of its gates left
  git -C "${KV[repo]}" worktree add -q --detach "$TMP" "$1" 2>/dev/null || park checkout_failed "cannot make the temporary checkout $TMP"
  prepare "$TMP" || { git -C "${KV[repo]}" worktree remove --force "$TMP"; park prepare_failed "preparing a temporary checkout failed: $D/prepare.log"; }
}

start_check() {
  local rc
  [ -z "$(rows_of start_check)" ] || return 0
  STEP=start
  prepare "$CO" || park prepare_failed "preparing the topic checkout failed; its log: $D/prepare.log"
  anchor_result "$(git -C "$CO" rev-parse HEAD)"
  [ "$ANCHOR_RC" -ne 1 ] || amend anchor \
    "the code the plan rests on changed on the target branch: $(grep -E '^anchor: [^ ]+ (changed|missing)' <<< "$ANCHOR_OUT" | tr '\n' ';')"
  [ "$ANCHOR_RC" -eq 0 ] || park anchors_unreadable "the anchors could not be checked: $(tail -1 <<< "$ANCHOR_OUT")"
  bash "$HERE/gate.sh" "$TOPIC" slice "$CO" --pristine > "$D/start-gates.log" 2>&1; rc=$?
  [ "$rc" -ne 1 ] || park gates_red_at_start "the slice gates are red on the commit the topic starts from, before any change: $D/start-gates.log"
  [ "$rc" -eq 0 ] || park start_refused "the slice gates could not run on the commit the topic starts from: $(tail -1 "$D/start-gates.log")"
  ledger start_check -; STEP=""
}

# answered <reason>...: the owner's ruling answered the last park, one of these
# reasons, and nothing this run did since acted on it: no adoption, no rebase
answered() {
  [ -f "$D/park" ] && [ "$(kvf "$D/park" resolved)" = 1 ] || return 1
  case " $* " in *" $(kvf "$D/park" reason) "*) ;; *) return 1 ;; esac
  complete "$D/ledger.tsv" | awk -F'\t' '$2 == "unpark" { u = NR } $2 == "adopt" || $2 == "rebase_end" { a = NR } END { exit !(u > a) }'
}

# --- an item: a slice, or the landing's rebase --------------------------------

# The kinds of item (protocol.md, "A run"): the prompt its implementer is first
# given, which is also its first step's key; the check its work passes; the
# review prompts, the first round's and the later rounds'; the fix prompt (a
# rebase's is folded into the commit it changes); the parks for where its
# implementer stopped for the owner and for a second review that still blocks
KINDS="slice implement checks review rereview fix blocked review_findings
land rebase land_check rebase-review rebase-rereview rebase-fix land_conflict rebase_findings
final final checks review rereview fix blocked review_findings"
kind() { read -r _ IMPL_PROMPT CHECK REVIEW REREVIEW FIX ASK STILL <<< "$(grep "^$1 " <<< "$KINDS")"; }

# rulings <slice> -> the owner's ruling files that bind this slice: its own
# and the topic-wide ones, oldest first; "none" when there is none
rulings() {
  local f out=""
  for f in $(active_rulings "$1" topic); do out+="${out:+, }\`$D/rulings/$f\`"; done
  printf '%s' "${out:-none}"
}
# commit_rules -> commit-message rules declared in topic.kv, or "none"
commit_rules() {
  local out=""
  [ -z "${KV[commit.subject_regex]:-}" ] || out+="commit.subject_regex=${KV[commit.subject_regex]}"
  [ -z "${KV[commit.trailers]:-}" ] || out+="${out:+, }commit.trailers=${KV[commit.trailers]}"
  [ -z "${KV[commit.forbid_trailers]:-}" ] || out+="${out:+, }commit.forbid_trailers=${KV[commit.forbid_trailers]}"
  printf '%s' "${out:-none}"
}

# same_branch: the topic branch is where the ledger left it (during a rebase,
# where the rebase's own last step left it). When it is not, the topic parks
# with what changed; once the owner rules, what the branch is now is adopted
# if every recorded commit is still on it
same_branch() {
  local tip head old new rd f
  fold_load; tip=${F[tip]}; head=$(git -C "$CO" rev-parse HEAD)
  [ "$head" != "$tip" ] || return 0
  old=$(git -C "$CO" merge-base "${KV[target]}" "$tip" 2>/dev/null) && new=$(git -C "$CO" merge-base "${KV[target]}" HEAD 2>/dev/null) \
    || park adopt_mismatch "cannot compare ${KV[branch]} (${tip:0:12}..${head:0:12}) against ${KV[target]}"
  # a commit pairs with its counterpart when what changed is smaller than the
  # commit itself: at git's default a small commit whose context a resolved
  # conflict changed reads as one gone and one added
  rd=$(git -C "$CO" range-diff --no-color --creation-factor=100 "$old..$tip" "$new..HEAD" 2>&1) \
    || park adopt_mismatch "cannot compare ${tip:0:12} and ${head:0:12}: $(tail -1 <<< "$rd")"
  # adopted only on the owner's ruling: the branch moved, or he rebased it
  # himself after a rebase that needed him
  if ! answered branch_moved land_conflict rebase_findings; then
    park branch_moved "the topic branch is at ${head:0:12}, not where the ledger left it (${tip:0:12}); changed: $(grep -c ' ! ' <<< "$rd"), added: $(grep -c ' > ' <<< "$rd"), gone: $(grep -c ' < ' <<< "$rd"). Put it back or leave it to be adopted, then rule which"
  fi
  # adoption: every commit the ledger recorded has its counterpart on the branch
  ! grep -q ' < ' <<< "$rd" || park adopt_mismatch "commits the ledger recorded are no longer on the branch: $(grep ' < ' <<< "$rd" | tr '\n' ';')"
  if [ "$new" != "$old" ]; then
    anchor_result "$new" -
    case $ANCHOR_RC in
      0) ;;
      1) amend anchor "the topic branch was adopted on a new base, where the code the plan rests on changed" ;;
      *) park anchors_unreadable "the anchors could not be checked on the adopted base: $(tail -1 <<< "$ANCHOR_OUT")" ;;
    esac
  fi
  bash "$HERE/gate.sh" "$TOPIC" slice "$CO" "$new" > "$D/adopt-gates.log" 2>&1 \
    || park gates_red_after_adopt "the slice gates are red on the adopted branch: $D/adopt-gates.log"
  ledger adopt "${SLICE:--}" "from=$tip" "changed=$(grep ' ! ' <<< "$rd" | awk '{ print $5 }' | tr '\n' ',')" "added=$(grep ' > ' <<< "$rd" | awk '{ print $5 }' | tr '\n' ',')"
  withdraw                                         # what is approved is what the branch was
}

# problems <base>: what the implementer's commits fail, one line each
problems() {
  local base=$1 c msg id t
  git -C "$CO" merge-base --is-ancestor "$base" HEAD 2>/dev/null || echo "HEAD is no longer on top of $base: earlier commits were rewritten or dropped"
  [ -n "$(git -C "$CO" rev-list "$base..HEAD" 2>/dev/null)" ] || [ "$IMPL_PROMPT" = final ] || echo "no commit was made on top of $base"   # the final gates' repair may make none
  [ "$(git -C "$CO" symbolic-ref -q HEAD)" = "refs/heads/${KV[branch]}" ] || echo "HEAD is not on the topic branch ${KV[branch]}"
  for c in $(git -C "$CO" rev-list --reverse "$base..HEAD" 2>/dev/null); do
    msg=$(git -C "$CO" log -1 --format=%B "$c")
    [ -z "${KV[commit.subject_regex]:-}" ] || head -1 <<< "$msg" | grep -qE -- "${KV[commit.subject_regex]}" \
      || echo "commit ${c:0:12}: its subject does not match commit.subject_regex (${KV[commit.subject_regex]})"
    for t in $(tr ',' ' ' <<< "${KV[commit.trailers]:-}"); do
      git -C "$CO" log -1 --format='%(trailers:only,unfold)' "$c" | grep -qi "^$t:" || echo "commit ${c:0:12}: no $t: trailer"
    done
    for t in $(tr ',' ' ' <<< "${KV[commit.forbid_trailers]:-}"); do
      git -C "$CO" log -1 --format='%(trailers:only,unfold)' "$c" | grep -qi "^$t:" && echo "commit ${c:0:12}: carries a $t: trailer"
    done
    while IFS= read -r id || [ -n "$id" ]; do
      [ -z "$id" ] || ! grep -qw -- "$id" <<< "$msg" || echo "commit ${c:0:12}: its message names the plan's slice $id, which the product repository does not know"
    done < "$TOPIC/plan/order"
  done
}

# records <base>: every slice gate green on every commit of the slice; a
# missing record is made, at HEAD in the topic checkout when it is clean,
# otherwise in a temporary clean checkout of that commit. rc 1: a gate is red;
# GATE_LOG then names the log.
records() {
  local base=$1 c c_base key fp missing n
  GATE_LOG=""
  for c in $(git -C "$CO" rev-list --reverse "$base..HEAD"); do
    c_base=$(git -C "$CO" rev-parse -q --verify "$c^^{commit}") || return 1
    missing=""
    for key in "${KV_ORDER[@]}"; do
      case $key in gate.slice.*) ;; *) continue ;; esac
      fp=$(cmd_fp "${KV[$key]}"); green "$TOPIC" "${key#gate.}" "$c" "$fp" "$c_base" || missing=1
    done
    [ -n "$missing" ] || continue
    n=$(gate_rows)
    if [ "$c" = "$(git -C "$CO" rev-parse HEAD)" ] && clean "$TOPIC" "$CO"; then
      bash "$HERE/gate.sh" "$TOPIC" slice "$CO" > "$D/fill.log" 2>&1 || { GATE_LOG=$(red_log "$D/fill.log" "$n"); return 1; }
    else
      temp_checkout "$c"
      bash "$HERE/gate.sh" "$TOPIC" slice "$TMP" --pristine > "$D/fill.log" 2>&1 \
        || { GATE_LOG=$(red_log "$D/fill.log" "$n"); git -C "${KV[repo]}" worktree remove --force "$TMP"; return 1; }
      git -C "${KV[repo]}" worktree remove --force "$TMP"
    fi
  done
  return 0
}
gate_rows() { [ -f "$D/gates.tsv" ] && complete "$D/gates.tsv" | wc -l | tr -d ' ' || echo 0; }
red_log() { # <fallback log> <rows before gate.sh>
  local l=""; [ ! -f "$D/gates.tsv" ] || l=$(complete "$D/gates.tsv" | awk -F'\t' -v n="$2" 'NR > n && $3 != "0" { l = $11 } END { print l }')
  printf '%s\n' "${l:-$1}"
}

recorded() { complete "$D/ledger.tsv" | awk -F'\t' -v g="${F[gen]:-0}" -v k="$1" -v s="$SLICE" -v f="$2" 'NR > g && $2 == k && $3 == s { for (i = 6; i <= NF; i++) if ($i == f) x = 1 } END { exit !x }'; }   # <kind> <key=value>: this item has such a row in this generation

# keyed <key> <role> [<input file> | <prompt> <SLOT=value>...]: the step its
# key names (protocol.md, "Taken up again"): done, SES is its session; else it
# is sent. A reviewer's step and the item's own go to a fresh session; any
# other goes to IMPL, the kept session, with its input, and when that session
# is gone or the step failed there, to a fresh one after the item's prompt
# with the input the step was first sent. Its result is then the sealed one.
same_cfg() { # <session dir>: session's backend/model/effort still matches delivery/topic.kv for SLICE
  [ "$(kvf "$1/session.kv" backend)" = "$(role_kv "$SLICE" implementer backend)" ] \
    && [ "$(kvf "$1/session.kv" model)" = "$(role_kv "$SLICE" implementer model)" ] \
    && [ "$(kvf "$1/session.kv" effort)" = "$(role_kv "$SLICE" implementer effort)" ]
}
keyed() {
  local key=$1 role=$2 d out first THEN="" THEN_FROM="" THEN_KIND="" SEND_OP=""; shift 2
  fold_load; read -r d out first <<< "${F[op.$key]:-}"; SES="$D/sessions/$d"; OUTCOME=$out
  case $role:$key:$out in
    *:done) [ "$role" = reviewer ] || SES=$IMPL ;;     # done before: the slice goes on in its kept session, whichever did it
    reviewer:*) SEND_OP=$key fresh reviewer "$@" ;;
    implementer:"$IMPL_PROMPT":*) SEND_OP=$key fresh implementer "$IMPL_PROMPT" "${IMPL_SLOTS[@]}" ;;
    *:failed|*:refused) THEN_FROM="$D/sessions/$first" THEN="$D/sessions/$first.${key/:/.}" THEN_KIND=${key%%:*} SEND_OP=$key fresh implementer "$IMPL_PROMPT" "${IMPL_SLOTS[@]}" ;;
    *) SES=$IMPL; same_cfg "$IMPL" || end_ses "$IMPL"
       step continue implementer "$IMPL" "$1" "input=${key%%:*}" "op=$key"
       [ "$OUTCOME" != refused ] || THEN_FROM="$IMPL" THEN=$1 THEN_KIND=${key%%:*} SEND_OP=$key fresh implementer "$IMPL_PROMPT" "${IMPL_SLOTS[@]}" ;;
  esac
  [ "$OUTCOME" = done ] || park sessions_failed "the $role's session failed its ${key%%:*} step: $(basename "$SES")" "$(kvf "$SES/outcome.kv" screen)"
  ses_current "$SES" || park session_unreadable "the $role's result changed after the runner sealed it: $SES/result.kv"
}

# repair <what failed>: back to the implementer's session, at most FIXES times
repair() {
  local n=1
  fold_load; [ "${F[repairs]}" -lt "$FIXES" ] || park checks_failed "$ITEM still fails its checks after $FIXES repairs: $1"
  stop_requested
  while [ -n "${F[op.repair:$n]:-}" ]; do n=$((n + 1)); done
  [ -e "$IMPL.repair.$n" ] || render repair "$IMPL" ITEM="$ITEM" BASE="$BASE" PROBLEMS="$1" > "$IMPL.repair.$n" || exit 30
  keyed "repair:$n" implementer "$IMPL.repair.$n"; IMPL=$SES
  item_result
}

# checks: the slice's commits since BASE pass every check, repaired as needed
checks() {
  local p
  while :; do
    p=$(problems "$BASE")
    if [ -n "$p" ]; then repair "$p"; continue; fi
    if ! records "$BASE"; then repair "a slice gate is red; its log: $GATE_LOG ($(tail -5 "$GATE_LOG" 2>/dev/null | tr '\n' ' '))"; continue; fi
    clean "$TOPIC" "$CO" || { repair "the checkout holds changes or untracked files no gate made: $(git -C "$CO" status --porcelain | head -5 | tr '\n' ' ')"; continue; }
    return 0
  done
}

# findings_of <review session> -> "<n>\t<class>" for every finding the review
# raised, by a finding.<n>= line of its result, a findings/<n>.md file, or
# both. The two must agree on a class of blocking, rule or note; a finding
# that has only one of the two, or whose two disagree, counts as blocking.
findings_of() {
  local d=$1 line n f c; local -A has=() said=()
  while IFS= read -r line; do
    n=${line%%=*}; n=${n#finding.}; has[$n]=1
    said[$n]=$(printf '%s' "${line#*=}" | tr 'A-Z' 'a-z' | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')
  done < <(grep -E '^[[:space:]]*finding\.[^=]+=' "$d/result.kv" 2>/dev/null | sed 's/^[[:space:]]*//')
  for f in "$d"/findings/*.md; do [ -e "$f" ] || continue; n=$(basename "$f" .md); [ -n "${has[$n]+x}" ] || { has[$n]=1; said[$n]=""; }; done
  for n in "${!has[@]}"; do
    f="$d/findings/$n.md"; c=""
    [ ! -f "$f" ] || c=$(hdr "$f" class | sed -n 1p | tr 'A-Z' 'a-z' | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')
    case $c in blocking|rule|note) [ "$c" = "${said[$n]}" ] || c=blocking ;; *) c=blocking ;; esac
    printf '%s\t%s\n' "$n" "$c"
  done | LC_ALL=C sort
}

# judge <review session>: VERDICT (conforms, findings or plan_amend) from what
# the review wrote, and TOFIX, its blocking and rule findings; notes stay out of TOFIX
judge() {
  local n c f v; VERDICT=conforms; TOFIX=""
  ses_current "$1" || park session_unreadable "the reviewer of $SLICE left a result that is not the one the runner sealed: $1/result.kv"
  [ "$(kvf "$1/result.kv" status)" = done ] \
    || park session_unreadable "the reviewer of $SLICE could not do its work: $1/result.kv"
  v=$(kvf "$1/result.kv" verdict)
  case $v in conforms|findings|plan_amend) ;; *) park session_unreadable "the reviewer of $SLICE wrote verdict=${v:-nothing}: $1/result.kv" ;; esac
  [ "$v" != plan_amend ] || { VERDICT=plan_amend; return 0; }
  while IFS=$'\t' read -r n c; do
    [ -n "$n" ] || continue
    [ "$c" != blocking ] || VERDICT=findings
    [ "$c" != note ] || continue
    f="$1/findings/$n.md"; [ -f "$f" ] || f="$1/result.kv, the line finding.$n"
    TOFIX+="${TOFIX:+, }\`$f\`"
  done < <(findings_of "$1")
  [ "$v" != findings ] || [ "$VERDICT" = findings ] \
    || park session_unreadable "the reviewer of $SLICE declared findings but left no blocking finding: $1/result.kv"
}

# review <round>: a fresh reviewer, the later ones with the review before to
# judge; sets REV, its session, and VERDICT and TOFIX
review() {
  local round=$1 head before after_head after prompt=$REVIEW r d; local -a more=()
  STEP=review
  # recorded before this conductor started: fold's review of this round, in this item's scope
  fold_load; r=${F[review.$round]:-}
  if [ -n "$r" ]; then read -r d REV_HEAD _ <<< "$r"; REV="$D/sessions/$d"; judge "$REV"
  else
    head=$(git -C "$CO" rev-parse HEAD) && before=$(git -C "$CO" status --porcelain --untracked-files=all) \
      || park checkout_failed "cannot read the topic checkout before review"
    [ "$round" -eq 1 ] || { prompt=$REREVIEW; more=(PREV="$REV" FROM="$REV_HEAD" ROUND="$round"); }
    keyed "review:${F[cuts]}.$round" reviewer "$prompt" SLICE="$SLICE" PLAN="$TOPIC/plan" CHECKOUT="$CO" BASE="$BASE" HEAD="$head" \
      RULES="${KV[rules]:-(the project declares none)}" GATES="$D/gates.tsv" NOTES="$IMPL/notes.md" PRIOR_NOTES="$D/notes.md" RULINGS="$(rulings "$SLICE")" \
      PREPARE="${KV[prepare]:-it declares none}" ONTO="$ONTO" OLD_BASE="$OLD_BASE" BEFORE="$BEFORE" ITEM="$ITEM" SPEC="$SPEC" "${more[@]}"
    after_head=$(git -C "$CO" rev-parse HEAD) && after=$(git -C "$CO" status --porcelain --untracked-files=all) \
      && [ "$after_head" = "$head" ] && [ "$after" = "$before" ] \
      || park reviewer_changed_code "the reviewer of $ITEM changed the checkout; review sessions read and do not write"
    REV=$SES; REV_HEAD=$head; judge "$REV"
    ledger review "$SLICE" "round=$round" "verdict=$VERDICT" "dir=$(basename "$REV")" "head=$head"
  fi
  end_ses "$REV"                                    # its verdict is recorded; a next round reads its files, not its session
  [ "$VERDICT" != plan_amend ] || amend reviewer "the reviewer of $ITEM, in full in $REV/amend.md: $(head -c 2000 "$REV/amend.md" 2>/dev/null)"
}

# item_result: every follow-up still follows the implementer's result contract;
# a runner outcome of done only says the session ended with a sealed result.
item_result() {
  case $(kvf "$IMPL/result.kv" status) in
    done) ;;
    blocked) park "$ASK" "the implementer of $ITEM needs the owner: $IMPL/question.md" ;;
    plan_amend) amend implementer "the implementer of $ITEM, in full in $IMPL/amend.md: $(head -c 2000 "$IMPL/amend.md" 2>/dev/null)" ;;
    *) park session_unreadable "the implementer's result says status=$(kvf "$IMPL/result.kv" status)" ;;
  esac
}

# fix [<ruling>]: the review's findings back to the implementer, with the
# owner's ruling on them when there is one, then the check again. Its answer
# may be a question for the owner, or that the plan must change.
fix() {
  local in="$IMPL.fix.$(basename "$REV")"
  STEP=fix; stop_requested
  [ -e "$in" ] || { render "$FIX" "$IMPL" ITEM="$ITEM" FINDINGS="$TOFIX" NOTES="$IMPL/notes.md" && { [ -z "${1:-}" ] || render ruling "$IMPL" RULING="$1"; }; } > "$in" || exit 30
  keyed "fix:$(basename "$REV")" implementer "$in"; IMPL=$SES
  item_result
  recorded fix "after=$(basename "$REV")" || ledger fix "$SLICE" "after=$(basename "$REV")" "blocking=$([ "$VERDICT" = findings ] && echo yes || echo no)"
  $CHECK
}

# ruled <reason> [<step>]: the owner's ruling on the last park, when that park
# was of the reason, in this item (at the step), and launch answered it
ruled() {
  [ "$(kvf "$D/park" reason)" = "$1" ] && [ "$(kvf "$D/park" slice)" = "$SLICE" ] && [ "$(kvf "$D/park" resolved)" = 1 ] \
    && { [ -z "${2:-}" ] || [ "$(kvf "$D/park" step)" = "$2" ]; } && ruling_for "$(kvf "$D/park" id)"
}

# begin: the item's implementer, up to the check of its work: its last step
# done, a failed one sent again, the first one when none was sent; then the
# plan's amendment while it was under way, and the owner's ruling on where
# it stopped for him
begin() {
  local c r
  IMPL_SLOTS=(SLICE="$SLICE" PLAN="$TOPIC/plan" CHECKOUT="$CO" BASE="$BASE" BRANCH="${KV[branch]}" ONTO="$ONTO" BEFORE="$BEFORE"
    RULES="${KV[rules]:-(the project declares none)}" COMMIT_RULES="$(commit_rules)" CAP_COMMIT="${KV[cap.commit_lines]:-none}" CAP_FILE="${KV[cap.file_lines]:-none}"
    GATE="bash $HERE/gate.sh $TOPIC slice $CO" NOTES="$D/notes.md" RULINGS="$(rulings "$SLICE")" LOG="$LOG" PROGRESS="$D/progress/$SLICE.md")
  fold_load; read -r IMPL _ c <<< "${F[impl]}"; IMPL="$D/sessions/$IMPL"; keyed "${c:-$IMPL_PROMPT}" implementer; IMPL=$SES
  # the plan came back amended while this slice was under way: its implementer
  # brings what it made in line with the plan as it is now, and the review
  # starts again
  if [ "${F[amended]%% *}" = "$(basename "$IMPL")" ]; then        # a session begun since never matches
    stop_requested
    [ -e "$IMPL.amended.${F[cuts]}" ] || render amended "$IMPL" SLICE="$SLICE" PLAN="$TOPIC/plan" BASE="$BASE" WHY="${F[amended]#* }" > "$IMPL.amended.${F[cuts]}" || exit 30
    keyed "amended:${F[cuts]}" implementer "$IMPL.amended.${F[cuts]}"; IMPL=$SES
  fi
  fold_load
  if { r=$(ruled "$ASK") || { r=$(ruled operator_stop) && [ "${F[kept]}" = "$(basename "$IMPL")" ]; }; } && [ -z "${F[op.ruled:$(basename "$r")]:-}" ]; then   # not yet the session's
    stop_requested
    [ -e "$IMPL.ruled.$(basename "$r")" ] || render ruled "$IMPL" SLICE="$SLICE" RULING="$r" > "$IMPL.ruled.$(basename "$r")" || exit 30
    keyed "ruled:$(basename "$r")" implementer "$IMPL.ruled.$(basename "$r")"; IMPL=$SES
  fi
  item_result; STEP=check; $CHECK
}

# reviews: a review that blocks gets one fix and a fresh review (round 2). When
# round 2 still blocks, the owner accepts (--accept), amends the plan, or rules
# one last fix, judged by a third and final review. When round 3 still blocks,
# only --accept, amend or redo answers: no further fix runs. Rule findings with
# nothing blocking go back once and are not reviewed again; notes start no fix.
reviews() {
  local round=1 r="" msg
  review 1
  while [ "$VERDICT" = findings ]; do
    msg="review $round of $ITEM still finds blocking problems: $REV/review.md"
    [ "$round" -lt "$MAX_REVIEWS" ] || msg="review $round of $ITEM is the last ($MAX_REVIEWS max) and still blocks (rule --accept or amend): $REV/review.md"
    # asked once: a fix that began was ruled on, whatever park came between it and its row
    if [ "$round" -ge 2 ] && ! recorded fix "after=$(basename "$REV")" && [ -z "${F[op.fix:$(basename "$REV")]:-}" ]; then
      r=$(ruled "$STILL" "review.$round") || { STEP="review.$round"; park "$STILL" "$msg"; }
      if [ "$(hdr "$r" accept | sed -n 1p)" = yes ]; then
        recorded accepted "review=$(basename "$REV")" || ledger accepted "$SLICE" "round=$round" "review=$(basename "$REV")" "ruling=$(basename "$r")"
        TOFIX=""; break
      fi
      [ "$round" -lt "$MAX_REVIEWS" ] || { STEP="review.$round"; park "$STILL" "$msg"; }
    fi
    [ "$round" -lt "$MAX_REVIEWS" ] || { STEP="review.$round"; park "$STILL" "$msg"; }
    fix "$r"; r=""; round=$((round + 1)); review "$round"
  done
  [ -z "$TOFIX" ] || fix
}

# the workflow this topic runs is still the version it was launched with
same_workflow() {
  local wt; wt=$(kvf "$D/workflow" path)
  [ "$(kvf "$D/workflow" commit)" = in-place ] && return 0
  [ "$(git -C "$wt" rev-parse HEAD 2>/dev/null)" = "$(kvf "$D/workflow" commit)" ] && git_clean "$wt"
}

slice() {
  local c planned made
  SLICE=$1; ITEM="slice $1"; SPEC="the slice, \`$TOPIC/plan/slices/$1.md\`"; kind slice
  STEP=start; same_workflow || park workflow_changed "the workflow checkout $(kvf "$D/workflow" path) is no longer at $(kvf "$D/workflow" commit) or holds changes; launch.sh launch --adopt takes the new version on"
  fold_load; [ -n "${F[impl]}" ] || same_branch                 # a slice under way has commits of its own on the branch
  fold_load; BASE=${F[tip]}                                       # after same_branch, which may record an adoption
  STEP=implement; begin
  # fewer commits than the slice lists: asked once, and then taken as said
  planned=$(hdr "$TOPIC/plan/slices/$SLICE.md" commit | grep -c .); made=$(git -C "$CO" rev-list --count "$BASE..HEAD")
  if [ "$made" -lt "$planned" ]; then
    stop_requested
    [ -e "$IMPL.count" ] || render count "$IMPL" SLICE="$SLICE" PLANNED="$planned" MADE="$made" NOTES="$IMPL/notes.md" > "$IMPL.count" || exit 30
    STEP=count; keyed count implementer "$IMPL.count"; IMPL=$SES
    item_result; STEP=check; checks
  fi
  reviews
  for c in $(git -C "$CO" rev-list --reverse "$BASE..HEAD"); do recorded commit "commit=$c" || ledger commit "$SLICE" "commit=$c" "$(git -C "$CO" log -1 --format=%s "$c")"; done
  publish; ledger slice_done "$SLICE"; SLICE=""; STEP=""
}
# publish: the item's implementer ends, and its notes join delivery/notes.md once, whole or not at all
publish() { end_ses "$IMPL"; [ ! -s "$IMPL/notes.md" ] || grep -qxF "## $ITEM, $(basename "$IMPL")" "$D/notes.md" 2> /dev/null \
  || { { cat "$D/notes.md" 2> /dev/null; printf '\n## %s, %s\n\n' "$ITEM" "$(basename "$IMPL")"; cat "$IMPL/notes.md"; } > "$D/notes.md.tmp" && mv "$D/notes.md.tmp" "$D/notes.md"; } || exit 30; }

# --- aligning the topic with its target -------------------------------------------

# onto: ONTO, the commit the topic lands on: the target, or its upstream when
# that is ahead; REMOTE says whether the upstream was read. Diverged, the two
# are the owner's to put in order.
onto() {
  local t u
  t=$(git -C "${KV[repo]}" rev-parse -q --verify "refs/heads/${KV[target]}") || park target_unreadable "cannot read the target branch ${KV[target]}"
  ONTO=$t; REMOTE=none
  git -C "${KV[repo]}" rev-parse -q --verify "${KV[target]}@{upstream}" > /dev/null 2>&1 || return 0
  if timeout 30 git -C "${KV[repo]}" fetch -q > /dev/null 2>&1; then REMOTE=read; else REMOTE=unread; fi
  u=$(git -C "${KV[repo]}" rev-parse "${KV[target]}@{upstream}")
  if git -C "${KV[repo]}" merge-base --is-ancestor "$u" "$t"; then ONTO=$t
  elif git -C "${KV[repo]}" merge-base --is-ancestor "$t" "$u"; then ONTO=$u
  else park target_diverged "${KV[target]} and its upstream have diverged; put them in order, then launch.sh launch"; fi
}

# align: the topic branch on top of ONTO. Without conflicts nothing is
# reviewed again: the changes are the ones reviewed. With conflicts the rebase
# is an item of the landing's kind (above): a session resolves them, keeping
# every commit and subject, and a reviewer reads what the resolution changed.
# An open rebase goes on where it stands; one no session worked on is the
# conductor's own: ended when the branch is rebased, else done again.
align() {
  SLICE=land; ITEM="the landing's rebase"; STEP=rebase; kind land
  fold_load; [ -n "${F[rebase]}" ] && [ -n "${F[impl]}" ] || abort_rebase   # a git rebase no session works on is the conductor's own
  if [ -z "${F[rebase]}" ]; then
    ! git -C "$CO" merge-base --is-ancestor "$ONTO" HEAD || return 0
    ledger rebase_begin land "before=$(git -C "$CO" rev-parse HEAD)" "onto=$ONTO"; fold_load
  fi
  BEFORE=$(field "${F[rebase]}" before); ONTO=$(field "${F[rebase]}" onto)
  OLD_BASE=$(git -C "$CO" merge-base "$ONTO" "$BEFORE"); SUBJECTS=$(git -C "$CO" log --format=%s "$OLD_BASE..$BEFORE")
  # ended before its row: the conductor's own rebase, which its shape tells from the owner's
  [ -n "${F[impl]}" ] || [ "$(git -C "$CO" rev-parse HEAD)" = "$BEFORE" ] || ! rebased || { rebase_end; return 0; }
  same_branch; fold_load; [ "$(cut -f2 <<< "${F[last]}")" != adopt ] || { rebase_end; return 0; }   # the owner's branch, adopted
  ! answered land_conflict || [ "$(hdr "$(ruling_for "$(kvf "$D/park" id)")" accept)" != yes ] || { rebase_end; return 0; }   # accepted: as its session left it
  if [ -z "${F[impl]}" ]; then
    git -C "$CO" rebase -q "$ONTO" > "$D/rebase.log" 2>&1 && { rebase_end; return 0; }
    git -C "$CO" rebase --abort
  fi
  RESOLVED=1; begin; reviews
  end_ses "$IMPL"
  rebase_end
}
abort_rebase() { local g; g=$(git -C "$CO" rev-parse --git-dir); [ ! -d "$g/rebase-merge" ] && [ ! -d "$g/rebase-apply" ] || git -C "$CO" rebase --abort; }
rebase_end() { land_anchors; ledger rebase_end land "after=$(git -C "$CO" rev-parse HEAD)"; }   # listed first: a rebase ended is one its anchors were read for
# land_anchors: the code the plan rests on that changed on the target, listed for the owner's report
land_anchors() {
  anchor_result "$ONTO" -
  case $ANCHOR_RC in
    0) : > "$D/land-anchors" ;;
    1) grep -E '^anchor: [^ ]+ (changed|missing)' <<< "$ANCHOR_OUT" > "$D/land-anchors" ;;
    *) park anchors_unreadable "the anchors could not be checked at landing: $(tail -1 <<< "$ANCHOR_OUT")" ;;
  esac
}

# rebased: the rebase kept the branch, its commits and their subjects, on
# top of ONTO, with nothing left over; land_check stops for the owner when not
rebased() {
  [ "$(git -C "$CO" symbolic-ref -q HEAD)" = "refs/heads/${KV[branch]}" ] && git -C "$CO" merge-base --is-ancestor "$ONTO" HEAD \
    && [ "$(git -C "$CO" log --format=%s "$ONTO..HEAD")" = "$SUBJECTS" ] && clean "$TOPIC" "$CO"
}
land_check() { rebased || park land_conflict "the rebase did not keep the branch's commits and subjects on top of $ONTO, or left the checkout unclean; before it the branch was at $BEFORE"; }

# --- the landing up to the approval ------------------------------------------

# final: the final gates on the topic's last commit, in a temporary clean
# checkout. Red, they are repaired once (mend); red after that, the plan goes back
final() {
  local tmp base rc n log
  STEP=final
  base=$(git -C "$CO" merge-base "$ONTO" HEAD) || park target_unreadable "cannot read the target branch ${KV[target]}"
  temp_checkout "$(git -C "$CO" rev-parse HEAD)"; tmp=$TMP; n=$(gate_rows)
  bash "$HERE/gate.sh" "$TOPIC" final "$tmp" "$base" --pristine > "$D/final.log" 2>&1; rc=$?
  git -C "${KV[repo]}" worktree remove --force "$tmp"
  [ "$rc" -ne 0 ] || { ledger final_gate - result=green; return 0; }
  log=$(red_log "$D/final.log" "$n")
  fold_load; [ "${F[final]%% *}" != repaired ] || amend final_gate "a final gate is red on the topic's last commit after its repair: $log" final_gate - result=red
  ledger final_gate - "log=$log" result=red; exec bash "$HERE/conductor.sh" "$TOPIC"   # the red first: mend, run before the landing, withdraws the approval
}

# mend: the final gates' repair, an item of the final kind, the approval withdrawn
# first: new commits, checked and reviewed as a slice's are; none when the cause lay outside the topic
mend() {
  withdraw; SLICE=land; ITEM="the final gates' repair"; STEP=final; kind final; BASE=$(cut -f4 <<< "${F[mend]}"); LOG=$(field "${F[mend]}" log)
  SPEC="the final gate red on \`$BASE\`, its log \`$LOG\`"; begin; [ "$(git -C "$CO" rev-parse HEAD)" = "$BASE" ] || reviews
  publish; ledger final_gate - result=repaired; SLICE=""; STEP=""
}

# request_approval [field...]: bind the owner's report to the exact range that
# was aligned and gated, not to a target that may move afterwards.
# final_green -> rc 0 when each final gate declared now is recorded green on the branch as it is now, and the last
# final gate since the slices were last done, redone or adopted ran on it and was green
final_green() { local k h base; h=$(git -C "$CO" rev-parse HEAD) && base=$(git -C "$CO" merge-base "$ONTO" "$h") || return 1
  [ "$base" != "$h" ] || base=""                    # target already fast-forwarded to HEAD (crash before ledger landed)
  for k in "${KV_ORDER[@]}"; do case $k in gate.final.*) green "$TOPIC" "${k#gate.}" "$h" "$(cmd_fp "${KV[$k]}")" "$base" || return 1 ;; esac; done
  fold_load; [ "${F[final]}" = "green $h" ]; }
# withdraw: the owner's approval no longer holds; a conductor that cannot remove it stops before it could land on it
withdraw() { rm -f "$D/approved" 2> /dev/null; [ ! -e "$D/approved" ] || { echo "$PROG: cannot withdraw the approval $D/approved" >&2; exit 30; }; }
request_approval() { ledger await_approval - "remote=$REMOTE" "onto=$ONTO" "head=$(git -C "$CO" rev-parse HEAD)" "$@"; }
# ask_again <field> <what happened>: the approval withdrawn, the owner is asked anew and told why, and the conductor ends
ask_again() { withdraw; request_approval "$1"; notice page ready "$(basename "$TOPIC"): $2: launch.sh status $TOPIC --land" || true; exit 0; }

landing() {
  local f
  SLICE=""; STEP=final
  fold_load; [ -n "${F[rebase]}" ] || same_branch      # an open rebase's branch is align's to judge
  # A conflict session after the latest approval invalidates it, even when a
  # crash has since closed the rebase. An open rebase also needs recovery.
  fold_load; [ "${F[approval]}" != stale ] || withdraw
  # the owner refused the approval: his ruling says what the plan must change
  [ -z "${F[awaiting]}" ] || ! f=$(ruling_for "approval.${F[awaiting]}") || amend owner "the owner did not approve the landing: $(sed '1,/^$/d' "$f" | tr '\n' ' ' | head -c 2000)"
  # put to the owner already, for the branch as it is, with no later slice, adoption or conflict: he decides
  [ -n "${F[rebase]}" ] || [ "${F[approval]}" != "current $(git -C "$CO" rev-parse HEAD)" ] || return 0
  onto; align; SLICE=""; final_green || final
  stop_requested
  # taken up again: a clean rebase keeps his approval; asked anew, for a conflict met since or a plan changed since, he
  # is asked with the earlier approval withdrawn, so it cannot land what he did not approve
  fold_load; [ "${F[approval]%% *}" != current ] || [ ! -f "$D/approved" ] || return 0
  withdraw; if [ "${F[approval]}" = stale ]; then request_approval realigned=yes; else request_approval; fi
  notice page ready "$(basename "$TOPIC") is ready to land: launch.sh status $TOPIC --land" || true
}

# --- the landing after the owner's approval -------------------------------------

# target_checkout -> the checkout that has the target branch checked out, if one does
target_checkout() {
  git -C "${KV[repo]}" worktree list --porcelain | awk -v b="refs/heads/${KV[target]}" '/^worktree / { w = substr($0, 10) } $0 == ("branch " b) { print w; exit }'
}

land() {
  local wt i anchors
  STEP=land
  # the target moved since the approval: aligned again, at most twice; a
  # rebase that met conflicts, or code the plan rests on that changed anew,
  # goes back to the owner, the rest lands without asking again
  for ((i = 0; ; i++)); do
    onto; git -C "$CO" merge-base --is-ancestor "$ONTO" HEAD && break
    [ "$i" -lt 2 ] || ask_again moved=yes "the target kept moving while it landed: approve again once it rests"
    anchors=$(cat "$D/land-anchors" 2>/dev/null); RESOLVED=""
    align; SLICE=""; final
    [ -z "$RESOLVED" ] && [ "$(cat "$D/land-anchors" 2>/dev/null)" = "$anchors" ] || ask_again realigned=yes "it was rebased again before landing: read what changed and approve again"
  done
  final_green || { SLICE=""; final; }               # what lands is what the final gates passed
  # only a merge in the checkout that has the target checked out keeps that
  # checkout's index right; with none, the branch itself moves, fast-forward only
  wt=$(target_checkout)
  if [ -n "$wt" ]; then git -C "$wt" merge -q --ff-only "${KV[branch]}" > "$D/land.log" 2>&1
  else git -C "${KV[repo]}" fetch -q . "${KV[branch]}:${KV[target]}" > "$D/land.log" 2>&1; fi \
    || park land_refused "git refused to fast-forward ${KV[target]}: $(tail -2 "$D/land.log" | tr '\n' ' ')"
  ledger landed - "target=$(git -C "${KV[repo]}" rev-parse "${KV[target]}")"
  notice info landed "$(basename "$TOPIC") has landed on ${KV[target]}; pushing it is the owner's" || true
  cleanup
}

# cleanup: what the topic made goes, with git's own refusals kept: a checkout
# that still holds untracked or changed files, a branch not merged. A review
# checkout goes only while it stands detached at its pin: one somebody works
# in, or made a commit in, is not the topic's to remove. What a redo set
# aside was kept for the slices done again, and goes with them landed. The
# topic's own checkout of the workflow stays: this program runs from it, and
# the landed topic is still read from it.
cleanup() {
  local f c kept="" wt main
  STEP=cleanup
  [ ! -f "$D/leftovers" ] || while IFS= read -r f; do [ -z "$f" ] || rm -f "$CO/$f"; done < "$D/leftovers"
  [ ! -e "$CO" ] || git -C "${KV[repo]}" worktree remove "$CO" >> "$D/land.log" 2>&1 || kept+="$CO "
  wt=$(target_checkout)
  ! git -C "${KV[repo]}" rev-parse -q --verify "refs/heads/${KV[branch]}" > /dev/null \
    || git -C "${wt:-${KV[repo]}}" branch -d "${KV[branch]}" >> "$D/land.log" 2>&1 || kept+="${KV[branch]} "
  while IFS=$'\t' read -r _ f c; do
    [ "$(git -C "$f" rev-parse HEAD 2> /dev/null)" = "$c" ] && ! git -C "$f" symbolic-ref -q HEAD > /dev/null || continue
    main=$(git -C "$f" worktree list --porcelain | sed -n '1s/^worktree //p')
    git -C "$main" worktree remove "$f" >> "$D/land.log" 2>&1 || kept+="$f "
  done < <([ ! -f "$TOPIC/plan/pins" ] || rows_good "$TOPIC/plan/pins" 3)
  for f in $(git -C "${KV[repo]}" for-each-ref --format='%(refname)' "refs/set-aside/${KV[branch]}/*"); do git -C "${KV[repo]}" update-ref -d "$f"; done
  ledger cleanup - ${kept:+"kept=${kept% }"}
  [ -z "$kept" ] || echo "$PROG: git kept these, which hold something not merged or not committed: $kept" >&2
}

# --- main ----------------------------------------------------------------------

ledger launch -                                    # each start of a conductor: a fresh count of attempts and repairs
# a park launch.sh resolved is recorded as answered, with the ruling that answered it
if [ -f "$D/park" ] && [ "$(kvf "$D/park" resolved)" = 1 ] \
   && ! rows_of unpark | awk -F'\t' -v id="id=$(kvf "$D/park" id)" '{ for (i = 6; i <= NF; i++) if ($i == id) f = 1 } END { exit !f }'; then
  ! f=$(ruling_for "$(kvf "$D/park" id)") || rows_of ruling | grep -qF $'\tfile='"$(basename "$f")"$'\t' || ledger ruling "$(kvf "$D/park" slice)" "file=$(basename "$f")" "scope=$(hdr "$f" scope | sed -n 1p)"
  ledger unpark "$(kvf "$D/park" slice)" "reason=$(kvf "$D/park" reason)" "id=$(kvf "$D/park" id)"
fi
fold_load; [ -z "${F[landed]}" ] || { [ -n "$(rows_of cleanup)" ] || cleanup; exit 0; }   # landed: only its cleanup can be left
stop_requested                                     # asked for while nothing ran: before anything else
start_check
take_up                                            # a step left open, before anything reads the checkout
while IFS= read -r id || [ -n "$id" ]; do
  [ -n "$id" ] || continue
  fold_load; case " ${F[done]} " in *" $id "*) continue ;; esac
  stop_requested
  slice "$id"
done < "$TOPIC/plan/order"
stop_requested
fold_load; [ -z "${F[mend]}" ] || mend             # a red final gate's repair, before the landing goes on
stop_requested
landing
[ ! -f "$D/approved" ] || land
exit 0
