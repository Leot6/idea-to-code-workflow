#!/usr/bin/env bash
# self-check.sh — planning's programs against synthetic topics: every reading
# of the convergence gate with a case that keeps it at 0 and one that does
# not, converge.sh, and dispatch.sh driving the runner's stand-in CLI. It
# tests what the programs decide, never how they or a prompt word it: the
# gate by its exit code, its five readings and the ids it names; a session's
# input by the values in its slots, against the prompt as it is now.
set -uo pipefail
export LC_ALL=C
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
ROOT=$(cd "$HERE/.." && pwd)
SECTIONS=(base facts decisions structure review execution report converge amendment dispatch monitor)
WEIGHTS=(1 15 5 5 20 3 2 3 8 15 8)
. "$ROOT/tools/section.sh"
section_cli planning "$@"
GATE="$HERE/converge_check.sh"; CONVERGE="$HERE/converge.sh"; DISPATCH="$HERE/dispatch.sh"; ANCHOR="$ROOT/contract/anchor.sh"
for tool in git tmux perl; do command -v "$tool" > /dev/null || { echo "self-check: $tool is not installed"; exit 2; }; done

T=$(mktemp -d "${TMPDIR:-/tmp}/planning-check.XXXXXX") || exit 2
T=$(cd "$T" && pwd -P)
SOCK="wfplan$$"
trap 'suite_cleanup "$T" "$SOCK"' EXIT
export XDG_CONFIG_HOME="$T/config" XDG_STATE_HOME="$T/state"
export GIT_AUTHOR_NAME=check GIT_AUTHOR_EMAIL=check@example.invalid GIT_COMMITTER_NAME=check GIT_COMMITTER_EMAIL=check@example.invalid

lacks() { if [[ $OUT == *"$2"* ]]; then no "$1"; else ok "$1"; fi; }
# opens <label> <the five readings> [<id>...]: the gate finds the plan not
# ready, with exactly these readings, and names each id
opens() {
  local label=$1 want=$2 id; shift 2
  [ "$RC" -eq 1 ] || { no "$label (rc $RC, expected 1)"; return; }
  [ "$(readings)" = "$want" ] || { no "$label (readings $(readings), expected $want)"; return; }
  for id in "$@"; do named "$id" || { no "$label (names no $id)"; return; }; done
  ok "$label"
}
named() { grep -qE "(^|[^A-Za-z0-9_-])$1([^A-Za-z0-9_-]|$)" <<< "$OUT"; }     # <id>: the output names it
# lines <label> <words>...: rc 0, and for each argument one line of the
# output holds every word of it ("a&b": the words a and b)
lines() {
  local label=$1 spec l w hit; local -a ws; shift
  [ "$RC" -eq 0 ] || { no "$label (rc $RC, expected 0)"; return; }
  for spec in "$@"; do
    IFS='&' read -ra ws <<< "$spec"; hit=""
    while IFS= read -r l; do
      hit=1; for w in "${ws[@]}"; do [[ $l == *"$w"* ]] || { hit=""; break; }; done
      [ -z "$hit" ] || break
    done <<< "$OUT"
    [ -n "$hit" ] || { no "$label (no line holds: ${spec//&/, })"; return; }
  done
  ok "$label"
}
# filled <input> <prompt> <SLOT=value>...: the prompt's line that holds the
# first slot named is in the input, each slot named holding its value and any
# other slot anything. The prompt is read as it is now, so its words may change.
filled() {
  perl -e '
    my ($in, $tpl, @kv) = @ARGV; my %v = map { /^([A-Z_]+)=(.*)$/s ? ($1, $2) : () } @kv;
    my ($first) = $kv[0] =~ /^([A-Z_]+)=/;
    open my $t, "<", $tpl or exit 2; my ($line) = grep { index($_, "{$first}") >= 0 } <$t>; defined $line or exit 2; chomp $line;
    my $re = join "", map { /^\{([A-Z_]+)\}$/ ? (exists $v{$1} ? quotemeta $v{$1} : ".*") : quotemeta } split /(\{[A-Z_]+\})/, $line;
    open my $i, "<", $in or exit 2; while (<$i>) { exit 0 if /^$re$/ } exit 1' "$1" "$HERE/prompts/$2" "${@:3}"
}
# refuses <label> <dispatch's arguments after the topic>...: dispatch refuses,
# and the topic's sessions are as they were
refuses() {
  local label=$1 before; shift
  before=$(ls -A "$TP/planning/sessions" 2>/dev/null)
  run bash "$DISPATCH" "$TP" "$@"
  [ "$RC" -eq 2 ] || { no "$label (rc $RC, expected 2)"; return; }
  [ "$(ls -A "$TP/planning/sessions" 2>/dev/null)" = "$before" ] || { no "$label (a session was started)"; return; }
  ok "$label"
}

# --- a product repository, its review checkout, and a topic every reading of which is 0
REPO="$T/repo"; REVIEW="$T/repo-review"
git init -q "$REPO" && git -C "$REPO" checkout -q -b main
mkdir -p "$REPO/src"
printf '%s\n' 'int limit(void)' '{' '    return 10;' '}' '' 'int other(void) { return 1; }' > "$REPO/src/a.c"
git -C "$REPO" add -A && git -C "$REPO" commit -q -m "first"
git -C "$REPO" worktree add -q --detach "$REVIEW" main
FIRST=$(git -C "$REPO" rev-parse HEAD)

G="$T/good/topic-x"; mkdir -p "$G/plan/slices" "$G/planning/sessions"
cat > "$G/topic.kv" <<EOF
repo=$REPO
target=main
verifier.backend=fake
verifier.model=$T/scenario
verifier.effort=low
meta.backend=fake
meta.model=$T/scenario
meta.effort=low
red.backend=fake
red.model=$T/scenario
red.effort=low
arch.backend=fake
arch.model=$T/scenario
arch.effort=low
execution.backend=fake
execution.model=$T/scenario
execution.effort=low
EOF
printf '## Core need\n\nThe limit must be configurable.\n\n## Scope\n\nin: the limit\n\n## Coverage\n\n| line | slices |\n|---|---|\n| the limit | s1 s2 |\n' > "$G/plan/context.md"
printf '# Invariants\n\nThe limit is read in one place.\n' > "$G/plan/invariants.md"
slice() { # <id> <header lines>...
  local id=$1; shift
  { printf '%s\n' "$@"; printf '\n## What\n\nchange limit()\n\n## Why\n\nthe need\n\n## Self-check\n\ncase limit_is_read: red while the change is missing\n'; } > "$PLAN/slices/$id.md"
}
PLAN="$G/plan"
slice s1 "commit: 40 read the limit from configuration"
slice s2 "after: s1" "commit: 30 use it" "commit: 20 document it"
printf 's1\ns2\n' > "$G/plan/order"
bash "$ANCHOR" pin "$G" product "$REVIEW" > /dev/null || { echo "self-check: cannot pin"; exit 2; }
A1=$(bash "$ANCHOR" add "$G" product src/a.c 1 4 limit > /dev/null && cut -f1 "$G/plan/anchors")
cat > "$G/planning/facts.md" <<EOF
# Facts

| id | claim | evidence | anchors |
|---|---|---|---|
| F-1 | limit() returns the constant 10 | sed -n 1,4p src/a.c | $A1 |
| F-2 | nothing else reads the limit | git grep -n limit: one hit | — |
EOF
cat > "$G/planning/design.md" <<'EOF'
# Design

| id | question | options | recommended, and why | conclusion |
|---|---|---|---|---|
| K-1 | file or flag | a file, a flag | a file | D-1 |
| K-2 | cache it | yes, no | no | default |
| K-3 | which is faster | a, b | a | F-2 |
EOF
cat > "$G/planning/decisions.md" <<'EOF'
# Decisions

| id | brief | the owner's words | overturns / reaffirms | accepts | state |
|---|---|---|---|---|---|
| D-1 | brief 1 §1 | "a file" | — | — | signed |
EOF

hash_of() { bash "$ROOT/contract/plan_check.sh" hash "$1"; }
fp_of() { bash -c '. "$1/lib.sh"; fact_fps "$2"' _ "$HERE" "$1" | awk -F'\t' -v x="$2" '$1 == (x "") { print $2; exit }'; }
inputs_of() { bash -c '. "$1/lib.sh"; TOPIC=$2; kv_load "$2/topic.kv"; topic_inputs' _ "$HERE" "$1"; }   # <topic>: its rules and gates, as a read records them
CLOCK=1000
# ses <topic> <name> <kind> <lens> <plan hash> [status=<s>] <result line>...: a
# session that ran and finished. It answers status=done unless told otherwise,
# and each finding line comes with its file. An execution read walked every
# slice, with the project's rules and gates as they are now.
ses() {
  local tp=$1 d="$1/planning/sessions/$2" kind=$3 lens=$4 h=$5 st=status=done a id; shift 5
  case ${1:-} in status=*) st=$1; shift ;; esac
  CLOCK=$((CLOCK + 10)); mkdir -p "$d/findings"
  printf 'kind=%s\nlens=%s\nplan=%s\nt=%s\ninputs=%s\n' "$kind" "$lens" "$h" "$CLOCK" "$(inputs_of "$tp")" > "$d/dispatch.kv"
  [ "$kind" != execution ] || cp "$tp/plan/order" "$d/assigned"
  [ "$kind" = verify ] || cp -R "$tp/plan" "$d/plan.read"                     # the plan as the session read it
  printf '%s\n' "$st" "$@" > "$d/result.kv"
  for a in "$@"; do
    case $a in finding.*=blocking|finding.*=note)
      id=${a%%=*}; id=${id#finding.}
      [ -e "$d/findings/$id.md" ] || printf 'title: %s\n\nbody\n' "$id" > "$d/findings/$id.md" ;;
    esac
  done
  seal "$d"
}
seal() { printf 'step=1\nstatus=done\nresult_fp=%s\nt=%s\n' "$(git hash-object --no-filters -- "$1/result.kv")" "$CLOCK" > "$1/outcome.kv"; }   # the runner's record of the result as it now is
assign() { # <topic> <session name> <fact id>...: what that verifier was given, at the facts' present text
  local tp=$1 d="$1/planning/sessions/$2" id; shift 2
  for id in "$@"; do printf '%s\t%s\n' "$id" "$(fp_of "$tp" "$id")"; done > "$d/assigned"
}
finding() { # <topic> <session> <id> <title> [<the plan files it is about>]
  { printf 'title: %s\n' "$4"; [ -z "${5:-}" ] || printf 'about: %s\n' "$5"; printf '\nbody\n'; } > "$1/planning/sessions/$2/findings/$3.md"
}
gapfiles() { local i; mkdir -p "$1/planning/sessions/$2/gaps"; for ((i = 1; i <= $3; i++)); do printf 'slice: %s\nblocking: %s\n\ngap %s\n' "${4:-s1}" "${5:-yes}" "$i" > "$1/planning/sessions/$2/gaps/$i.md"; done; }   # <topic> <session> <n> [<slice>] [<blocking: yes|no>]
H=$(hash_of "$G")
ses "$G" verify-1 verify "" "$H" F-1=verified F-2=verified; assign "$G" verify-1 F-1 F-2
ses "$G" review-meta-1 review meta "$H"
ses "$G" review-red-1 review red "$H" finding.red-1=note; finding "$G" review-red-1 red-1 "a note about wording"
ses "$G" review-arch-1 review arch "$H"
ses "$G" execution-1 execution "" "$H" gaps=0

N=0; TP=""
fresh() {
  set -e  # a broken topic copy must stop this section, never pass with missing setup
  N=$((N + 1)); TP="$T/t$N/topic-x"; mkdir -p "$T/t$N"; cp -R "$G" "$TP"; PLAN="$TP/plan"
  set +e
}
gate() { run bash "$GATE" "$TP"; }
reading() { sed -n "s/^$1=//p" <<< "$OUT"; }
readings() { printf '%s' "$(reading facts) $(reading decisions) $(reading structure) $(reading review) $(reading executable)"; }
edit() { sed "$2" "$1" > "$T/edit" && cat "$T/edit" > "$1"; }                                           # <file> <sed program>
replan() { H2=$(hash_of "$TP"); }                                                                        # the plan changed: its new hash

# the target's three states every section can rely on: original, moved beside
# the anchor, and changed inside it; the review checkout stays at the pin
perl -pi -e 'print "/* a header */\n" if $. == 1' "$REPO/src/a.c"; git -C "$REPO" commit -q -am "a line above"
BESIDE=$(git -C "$REPO" rev-parse HEAD)
perl -pi -e 's/return 10;/return 11;/' "$REPO/src/a.c"; git -C "$REPO" commit -q -am "the limit changes"
CHANGED=$(git -C "$REPO" rev-parse HEAD)
git -C "$REPO" rm -q src/a.c && git -C "$REPO" commit -q -m "the file goes"
git -C "$REPO" reset -q --hard "$BESIDE"
# a topic branch from there, which changes the limit and then changes it again
git -C "$REPO" checkout -q -b topic; perl -pi -e 's/return 10;/return 12;/' "$REPO/src/a.c"; git -C "$REPO" commit -q -am "the topic's limit"
TIP1=$(git -C "$REPO" rev-parse HEAD)
perl -pi -e 's/return 12;/return 13;/' "$REPO/src/a.c"; git -C "$REPO" commit -q -am "and again"; TIP2=$(git -C "$REPO" rev-parse HEAD)
git -C "$REPO" checkout -q main
amended() {
  fresh
  printf 'hash: %s\ntime: 2000\nsigned: planning/decisions.md D-1\n' "$H" > "$TP/plan.converged"
  printf 'cause: implementer\nbase: %s\ntip: %s\ndone: s1\n\nwhy\n' "$FIRST" "$FIRST" > "$TP/plan.amend"; cp -R "$PLAN" "$TP/planning/converged"
  slice s3 "after: s2" "commit: 10 the missing case"; printf 's1\ns2\ns3\n' > "$PLAN/order"
  CLOCK=3000; replan
}

if section base; then
echo "a plan that can go to the owner"
files() { (cd "$TP" && find . -type f -exec cksum {} + | sort); }
fresh; BEFORE=$(files); gate; expect "every reading is 0 and the gate passes the plan" 0
is "the five readings" "$(readings)" "0 0 0 0 0"
[ "$(files)" = "$BEFORE" ] && ok "the gate wrote nothing" || no "the gate wrote nothing"

fi; section_end
if section facts; then
echo "facts"
fresh; edit "$TP/planning/facts.md" 's/returns the constant 10/returns ten/'; gate
opens "a fact restated after it was verified is unverified again, and only that one" "1 0 0 0 0" F-1
fresh; ses "$TP" verify-2 verify "" "$H" F-1=disputed; assign "$TP" verify-2 F-1; gate
opens "a fact one verifier disputes at its present text is not verified, whatever another said" "1 0 0 0 0" F-1
fresh; ses "$TP" verify-2 verify "" "$H" F-1=disputed; assign "$TP" verify-2 F-1
edit "$TP/planning/facts.md" 's/returns the constant 10/returns 10, a literal/'; ses "$TP" verify-3 verify "" "$H" F-1=verified; assign "$TP" verify-3 F-1; gate
expect "restated and verified by a fresh verifier, it is" 0
fresh; edit "$TP/planning/facts.md" 's/^| F-2 | /|   F-2   |   /'; gate
expect "a row re-aligned and not restated keeps its verdict" 0
fresh; rm -rf "$TP/planning/sessions/verify-1"; ses "$TP" verify-2 verify "" "$H" F-1=disputed F-2=verified; assign "$TP" verify-2 F-1 F-2
edit "$TP/planning/sessions/verify-2/result.kv" 's/F-1=disputed/F-1=verified/'; gate
opens "a verdict changed in a result file after the session ended does not count" "2 0 0 0 0" F-1 F-2
fresh; rm -rf "$TP/planning/sessions/verify-1"; ses "$TP" review-meta-2 review meta "$H" F-1=verified F-2=verified; assign "$TP" review-meta-2 F-1 F-2; gate
opens "only a verifier's verdict counts for a fact" "2 0 0 0 0" F-1 F-2
fresh; edit "$TP/planning/facts.md" "/^| F-1 /s/| $A1 |/| nowhere-1 |/"; gate
opens "a fact that lists an anchor nobody registered is not verified" "1 0 0 0 0" F-1
fresh; A9=$(bash "$ANCHOR" add "$TP" product src/a.c 6 6 other > /dev/null && sed -n '$p' "$PLAN/anchors" | cut -f1)
edit "$TP/planning/facts.md" "/^| F-1 /s/| $A1 |/| $A1, $A9,$A1 |/"; ses "$TP" verify-2 verify "" "$H" F-1=verified; assign "$TP" verify-2 F-1; gate
expect "a fact that lists its anchors apart by commas, a blank after one or not, is verified like any other" 0
fresh; printf 'p2\t%s\t%s\n' "$REVIEW" "$FIRST" >> "$PLAN/pins"; printf 'x-2\tp2\tsrc/a.c\t3\t3\treturn\n' >> "$PLAN/anchors"
edit "$TP/planning/facts.md" "/^| F-1 /s/| $A1 |/| $A1 x-2 |/"; ses "$TP" verify-2 verify "" "$H" F-1=verified; assign "$TP" verify-2 F-1
edit "$PLAN/pins" "/^p2/s/$FIRST/$BESIDE/"; gate
is "an anchor is read at its own pin: a fact with two on one file, at two pins, is unverified once either pin reads otherwise" "$(reading facts) $(grep -c 'fact F-1 is not verified' <<< "$OUT")" "1 1"
fresh; edit "$TP/planning/facts.md" '/^| F-1 /d'; sed -n '/^| F-1 |/s/a1/nowhere-1/p' "$HERE/templates/facts.md" >> "$TP/planning/facts.md"; ses "$TP" verify-2 verify "" "$H" F-1=verified F-2=verified; assign "$TP" verify-2 F-1 F-2; gate
opens "nor one written as the template shows it, whatever a verifier says" "1 0 0 0 0" F-1
fresh; cat "$TP/planning/facts.md" > "$T/f"; sed -n '/^| F-2 /p' "$T/f" >> "$TP/planning/facts.md"; gate
opens "a fact id that appears twice is counted" "1 0 0 0 0" F-2
fresh; printf '| **F-3** | a fact in bold | — | — | — |\n' >> "$TP/planning/facts.md"; gate
opens "a fact row whose id a program cannot read is counted, not passed over" "1 0 0 0 0"
fresh; rm -rf "$TP/planning/sessions/verify-1"; awk '/^\| F-[12] \|/ { sub(/^\| /, "  |\t"); sub(/ \|/, "\t|") } { print }' "$TP/planning/facts.md" > "$T/f" && cat "$T/f" > "$TP/planning/facts.md"; gate
opens "rows indented or padded with tabs are read like any other" "2 0 0 0 0" F-1 F-2
fresh; rm "$TP/planning/facts.md"; gate; opens "no fact table is counted, and a fork resting on one of its facts" "1 1 0 0 0" K-3
fresh; edit "$TP/topic.kv" 's/^target=main$/target=nosuch/'; gate
opens "a target branch that cannot be read is counted" "1 0 0 0 0"
fresh; run env TMPDIR="$T/none" bash "$GATE" "$TP"; expect "a gate that cannot keep what it reads of the facts refuses: it counts none of them verified" 2
fresh; printf 'x-9\tnopin\tsrc/a.c\t1\t2\tlimit\n' >> "$PLAN/anchors"; gate
opens "anchors that cannot be checked are counted, and the slices walked stand" "1 0 1 0 0"
# the target branch changes inside the anchored region, then loses its file
git -C "$REPO" reset -q --hard "$CHANGED"
fresh; gate; opens "an anchor whose content changed on the target branch is counted, as one" "1 0 0 0 0" "$A1"
git -C "$REPO" rm -q src/a.c && git -C "$REPO" commit -q -m "the file goes"
fresh; gate; opens "an anchor whose file is gone on the target branch is counted" "1 0 0 0 0" "$A1"
git -C "$REPO" reset -q --hard "$BESIDE"

fi; section_end
if section decisions; then
echo "decisions"
fresh; printf '| D-2 | brief 2 §1 | — | — | — | — | proposed |\n' >> "$TP/planning/decisions.md"; gate
opens "a decision waiting for the owner is counted" "0 1 0 0 0" D-2
fresh; edit "$TP/planning/decisions.md" '/^| D-1 /s/signed/agreed/'; gate
opens "a decision whose state cannot be read is counted, not passed over, and so is the fork resting on it" "0 2 0 0 0" D-1 K-1
fresh; edit "$TP/planning/design.md" '/^| K-2 /s/| default |$/| — |/'; gate
opens "a fork without a conclusion is counted" "0 1 0 0 0" K-2
fresh; edit "$TP/planning/design.md" '/^| K-1 /s/| D-1 |$/| D-9 |/'; gate
opens "so is a fork resting on a decision that is not signed" "0 1 0 0 0" K-1
fresh; edit "$TP/planning/design.md" '/^| K-3 /s/| F-2 |$/| F-9 |/'; gate
opens "and one resting on a fact that is not in the table" "0 1 0 0 0" K-3
fresh; edit "$TP/planning/design.md" '/^| K-2 /s/| default |$/| maybe |/'; gate
opens "and one whose conclusion is no fact, decision or default" "0 1 0 0 0" K-2
fresh; cat "$TP/planning/decisions.md" > "$T/f"; sed -n '/^| D-1 /p' "$T/f" >> "$TP/planning/decisions.md"; gate
opens "a decision id that appears twice is counted" "0 1 0 0 0" D-1
fresh; printf '| D-2 (draft) | brief 2 §1 | — | — | — | — | proposed |\n' >> "$TP/planning/decisions.md"; gate
opens "a decision row whose id a program cannot read is counted" "0 1 0 0 0"
fresh; printf '| K-4. | a fork written oddly | a, b | a | — |\n' >> "$TP/planning/design.md"; gate
opens "a fork row whose id a program cannot read is counted" "0 1 0 0 0"
fresh; rm "$TP/planning/design.md"; gate; opens "no design is counted" "0 1 0 0 0"
fresh; printf '\n| line | in or out | from the words |\n|---|---|---|\n| migrate the TASK-12 records | in | "move TASK-12 over" |\n' >> "$TP/planning/design.md"
printf '\n| what the design adds | fact row |\n|---|---|\n| a PDF-2 exporter | F-2 |\n\n| passage | what the code shows | proposed |\n|---|---|---|\n| README, the F-1 note | limit is 10 | record only |\n| /srv/docs/RFC-F-7.md | the limit | record only |\n' >> "$TP/planning/facts.md"; gate
expect "other tables may name ids and words ending in one: they are no rows of the id tables" 0

fi; section_end
if section structure; then
echo "structure"
fresh; edit "$PLAN/slices/s1.md" '/^## Why/,/^$/d'; replan; gate
expect "what plan_check reports is counted under structure" 1; [ "$(reading structure)" -ge 1 ] && ok "at least once" || no "at least once"
fresh; echo "cap.commit_lines=35" >> "$TP/topic.kv"; gate
opens "a planned commit over the project's own cap is counted, once" "0 0 1 0 0" s1
fresh; echo "slice.max_commits=1" >> "$TP/topic.kv"; gate
opens "a slice with more commits than the limit is counted" "0 0 1 0 0" s2
fresh; echo "slice.max_diff_lines=45" >> "$TP/topic.kv"; gate
opens "a slice with more estimated lines than the limit is counted" "0 0 1 0 0" s2
fresh; echo "slice.max_diff_lines=90" >> "$TP/topic.kv"; gate; expect "a slice under its limits is not" 0
fresh; echo "slice.max_diff_lines=90" >> "$TP/topic.kv"; printf 'after: s1\nrisk: high\n' > "$T/h"; sed '1d' "$PLAN/slices/s2.md" >> "$T/h"; cat "$T/h" > "$PLAN/slices/s2.md"
replan; gate; opens "a high-risk slice has half the limits" "0 0 1 1 1" s2
fresh; echo "slice.max_commits=3" >> "$TP/topic.kv"; printf 'after: s1\nrisk: high\n' > "$T/h"; sed '1d' "$PLAN/slices/s2.md" >> "$T/h"; cat "$T/h" > "$PLAN/slices/s2.md"
replan; gate; opens "the commit limit too" "0 0 1 1 1" s2
fresh; printf 'hash: %s\ntime: 2000\nsigned: planning/decisions.md D-1\n' "$H" > "$TP/plan.converged"; rm "$TP/planning/sessions/execution-1/result.kv"; gate
expect "a converged plan as it converged passes without its execution result" 0
is "the minimal signed handoff replays five zero readings without recomputation" "$(readings)" "0 0 0 0 0"
printf '\nmore\n' >> "$PLAN/slices/s1.md"; replan; ses "$TP" execution-2 execution "" "$H2" gaps=0; gate
opens "a converged plan changed with no plan.amend is counted" "0 0 1 0 0"
printf '| D-2 | brief 3 §1 | "signed, plan %s" | — | — | — | signed |\n' "$H2" >> "$TP/planning/decisions.md"
run bash "$CONVERGE" "$TP" D-2; expect "and converge.sh does not take it" 1

fi; section_end
if section review; then
echo "review"
fresh; rm -rf "$TP/planning/sessions/review-red-1"; gate
opens "a lens that returned nothing is a broken instrument, not zero findings" "0 0 0 1 0" red
fresh; rm -rf "$TP/planning/sessions/review-red-1"; ses "$TP" review-red-2 review red "$H" status=blocked; gate
opens "a lens that answered it was blocked has no result either" "0 0 0 1 0" red
fresh; ses "$TP" review-arch-1 review arch "$H" finding.arch-1=blocking; finding "$TP" review-arch-1 arch-1 "s2 uses what s1 does not define"; gate
opens "an open blocking finding is counted" "0 0 0 1 0" arch-1
ses "$TP" reread-arch-1 reread arch "$H" closed.arch-1=fixed; gate
expect "a re-read of this plan that says it no longer holds closes it" 0
fresh; ses "$TP" review-arch-1 review arch "$H" finding.arch-1=blocking; ses "$TP" reread-arch-1 reread arch "$H" closed.arch-1=fixed; ses "$TP" reread-arch-2 reread arch "$H" closed.arch-1=no; gate
opens "and a later re-read of the same plan that says it still holds keeps it open" "0 0 0 1 0" arch-1
fresh; ses "$TP" review-arch-1 review arch "$H" finding.arch-1=blocking; ses "$TP" reread-red-1 reread red "$H" closed.arch-1=fixed; gate
opens "nor does another lens's re-read" "0 0 0 1 0" arch-1
fresh; ses "$TP" review-arch-1 review arch "$H" finding.arch-1=blocking; ses "$TP" reread-arch-1 reread arch "$H" closed.arch-9=fixed; gate
opens "nor a re-read that did not judge it" "0 0 0 1 0" arch-1
fresh; ses "$TP" review-arch-1 review arch "$H" finding.arch-1=blocking
mkdir -p "$TP/planning/sessions/reread-arch-1"; printf 'kind=reread\nlens=arch\nplan=%s\nt=5000\n' "$H" > "$TP/planning/sessions/reread-arch-1/dispatch.kv"
printf 'status=done\nclosed.arch-1=fixed\n' > "$TP/planning/sessions/reread-arch-1/result.kv"; gate
opens "a closing verdict the author wrote, with no session behind it, does not count" "0 0 0 1 0" arch-1
fresh; ses "$TP" review-arch-1 review arch "$H" finding.arch-1=blocking; ses "$TP" reread-arch-1 reread arch "$H" closed.arch-1=no
edit "$TP/planning/sessions/reread-arch-1/result.kv" 's/closed.arch-1=no/closed.arch-1=fixed/'; gate
opens "nor one edited into a re-read's result afterwards" "0 0 0 1 0" arch-1
fresh; ses "$TP" review-arch-1 review arch "$H" finding.arch-1=blocking; ses "$TP" reread-arch-1 reread arch "$H" closed.arch-1=fixed
edit "$TP/planning/sessions/reread-arch-1/outcome.kv" 's/^status=done$/status=failed/'; gate
opens "nor the result of a re-read whose step the runner judged failed" "0 0 0 1 0" arch-1
fresh; ses "$TP" review-arch-1 review arch "$H" finding.arch-1=blocking; ses "$TP" reread-arch-1 reread arch "$H" closed.arch-1=fixed
printf '\nmore\n' >> "$PLAN/slices/s2.md"; replan; ses "$TP" execution-2 execution "" "$H2" gaps=0; gate
opens "a re-read's verdict does not outlive the plan it read" "0 0 0 1 0" arch-1
ses "$TP" reread-arch-2 reread arch "$H2" closed.arch-1=fixed; gate; expect "a re-read of the plan as it is now closes it again" 0
# closed() <about: of arch-1>: arch-1 raised about those files, and a re-read of this plan that closed it
closed() { fresh; ses "$TP" review-arch-1 review arch "$H" finding.arch-1=blocking; finding "$TP" review-arch-1 arch-1 "t" "$1"; ses "$TP" reread-arch-1 reread arch "$H" closed.arch-1=fixed; }
closed "context.md, slices/s1.md"; printf '\nmore\n' >> "$PLAN/slices/s2.md"; replan; ses "$TP" execution-2 execution "" "$H2" gaps=0; gate
expect "a re-read's verdict holds while the files its finding is about, listed with commas, are as it read them" 0
run bash "$GATE" "$TP" report; lines "and the owner's report says which files those are" "arch-1&fixed&(about: context.md slices/s1.md)"
printf '\nmore\n' >> "$PLAN/slices/s1.md"; replan; ses "$TP" execution-3 execution "" "$H2" gaps=0; gate
opens "it holds no more once one of them changed" "0 0 0 1 0" arch-1
closed ../topic.kv; printf '\nmore\n' >> "$PLAN/slices/s2.md"; replan; ses "$TP" execution-2 execution "" "$H2" gaps=0; gate
opens "a finding about a file outside the plan is about the whole plan" "0 0 0 1 0" arch-1
closed 'c*.md'; printf '\nmore\n' >> "$PLAN/slices/s2.md"; replan; ses "$TP" execution-2 execution "" "$H2" gaps=0
run bash -c 'cd "$1" && exec bash "$2" "$3"' _ "$PLAN" "$GATE" "$TP"
opens "so is one about a pattern, which names no file whatever directory the gate runs in" "0 0 0 1 0" arch-1
closed slices/s1.md; ses "$TP" review-arch-2 review arch "$H" finding.arch-1=blocking; printf '\nmore\n' >> "$PLAN/slices/s2.md"; replan; ses "$TP" execution-2 execution "" "$H2" gaps=0; gate
opens "so is one that any session that raised it wrote about no file" "0 0 0 1 0" arch-1
closed slices/s1.md; printf '\nmore\n' >> "$PLAN/slices/s1.md"; replan; ses "$TP" reread-arch-2 reread arch "$H2" closed.arch-1=fixed
printf '\nmore\n' >> "$PLAN/slices/s2.md"; replan; ses "$TP" execution-2 execution "" "$H2" gaps=0; gate
expect "each re-read is held to its own copy: one that read the file as it is now closes what an earlier one read otherwise" 0
closed slices/s1.md; bash "$ANCHOR" add "$TP" product src/a.c 6 6 other > /dev/null; gate
expect "registering an anchor, the pins staying where they are, reopens nothing" 0
closed slices/s1.md; bash "$ANCHOR" repin "$TP" product "$BESIDE" > /dev/null; gate
opens "a pin moved, its anchored lines the same, reopens what was read at the old one" "0 0 0 1 2" arch-1
git -C "$REVIEW" checkout -q --detach "$FIRST"
fresh; ses "$TP" review-arch-1 review arch "$H" finding.arch-1=blocking; ses "$TP" review-arch-2 review arch "$H" finding.arch-1=blocking
printf '| D-2 | brief 2 §1 | "accept it" | — | — | arch-1 | signed |\n' >> "$TP/planning/decisions.md"; gate
expect "a signed decision that accepts a finding closes it" 0
edit "$TP/planning/decisions.md" '/^| D-2 /s/| arch-1 |/| arch-1,red-9 |/'; gate
expect "and so it does when it lists the findings with a comma between them" 0
fresh; ses "$TP" review-arch-1 review arch "$H" finding.arch-1=blocking
printf '| D-2 | brief 2 §1 | "accept it" | — | — | arch-10 | signed |\n' >> "$TP/planning/decisions.md"; gate
opens "one that accepts arch-10 does not accept arch-1" "0 0 0 1 0" arch-1
fresh; ses "$TP" review-arch-1 review arch "$H" finding.arch-1=blocking
printf '| D-2 | brief 2 §1 | — | — | — | arch-1 | proposed |\n' >> "$TP/planning/decisions.md"; gate
opens "one not yet signed does not" "0 1 0 1 0" arch-1 D-2
fresh; ses "$TP" reread-red-1 reread red "$H" finding.red-2=blocking; gate
opens "a problem a re-read raises is a finding like any other" "0 0 0 1 0" red-2
# written <its result, printf escapes> [file]: a second arch review, beside the first
# one's valid result, raises arch-1 so, with the finding's file when asked
written() {
  local d
  fresh; d="$TP/planning/sessions/review-arch-2"; ses "$TP" review-arch-2 review arch "$H"
  printf "$1" > "$d/result.kv"
  [ -z "${2:-}" ] || printf 'title: t\n\nbody\n' > "$d/findings/arch-1.md"
  seal "$d"; gate
}
written 'status=done\nfinding.arch-1=yes\n' file; opens "a finding whose line says neither blocking nor note counts as blocking" "0 0 0 1 0" arch-1
written 'status=done\n' file; opens "so does a finding file its result does not list" "0 0 0 1 0" arch-1
fresh; ses "$TP" review-arch-2 review arch "$H" finding.arch-1=note; ses "$TP" review-arch-3 review arch "$H"; printf 'title: t\n\nbody\n' > "$TP/planning/sessions/review-arch-3/findings/arch-1.md"; gate
opens "though an earlier session's result lists that id" "0 0 0 1 0" arch-1
written 'status=done\nfinding.arch-1=note\n' ""; opens "and a finding line with no file" "0 0 0 1 0" arch-1
written 'status=done\r\nfinding.arch-1=blocking\r\n' file; opens "a result written with carriage returns is read: its blocking finding counts" "0 0 0 1 0" arch-1
written 'status=done\r\nfinding.arch-1=note\r\n' file; expect "and its note is a note" 0
written 'status=done \nfinding.arch-1=note \n' file; expect "so is one with blanks after its values" 0
written 'status=done\nfinding.arch-1=Note\n' file; expect "and one in capitals" 0
written 'status=done\nfinding.arch-1=yes\n' file; ses "$TP" reread-arch-1 reread arch "$H" closed.arch-1=fixed; gate
expect "a finding that cannot be read is closed like any blocking one" 0
fresh; ses "$TP" review-arch-2 review arch "$H" finding.arch-1=note; ses "$TP" review-arch-3 review arch "$H" finding.arch-1=blocking; gate
opens "so is one two reviews of a lens both raise, a note and then blocking" "0 0 0 1 0" arch-1
fresh; ses "$TP" review-arch-1 review arch "$H" finding.arch-1=blocking; ses "$TP" reread-arch-1 reread arch "$H" closed.arch-1=no finding.arch-1=blocking; gate
opens "an id two sessions raise is one finding" "0 0 0 1 0" arch-1
ses "$TP" reread-arch-2 reread arch "$H" closed.arch-1=fixed; gate
opens "a re-read that raises it again and says it still holds is not undone by asking again" "0 0 0 1 0" arch-1
printf '\nmore\n' >> "$PLAN/slices/s2.md"; replan; ses "$TP" execution-2 execution "" "$H2" gaps=0; ses "$TP" reread-arch-3 reread arch "$H2" closed.arch-1=fixed; gate
expect "closed by a later re-read that raised it in none of its sessions" 0
fresh; ses "$TP" review-arch-1 review arch "$H" finding.arch-1=blocking; ses "$TP" reread-arch-1 reread arch "$H" closed.arch-1=yes; gate
opens "a re-read verdict that is neither fixed, refuted nor no closes nothing" "0 0 0 1 0" arch-1
fresh; ses "$TP" reread-arch-1 reread arch "$H" finding.arch-5=blocking closed.arch-5=fixed; gate
opens "a session cannot close a finding it raises itself" "0 0 0 1 0" arch-5
fresh; printf '\nOne more sentence.\n' >> "$PLAN/context.md"; replan; ses "$TP" execution-2 execution "" "$H2" gaps=0; gate
opens "a change to what meta answers for, with no re-read by meta, is counted, and nothing else is" "0 0 0 1 0" meta
ses "$TP" reread-meta-1 reread meta "$H2"; gate; expect "its re-read of the plan as it is now settles that" 0
fresh; edit "$PLAN/slices/s1.md" 's/^commit: 40 read/commit: 40 first read/'; replan; ses "$TP" execution-2 execution "" "$H2" gaps=0; gate
opens "a change to a slice's header is arch's to re-read" "0 0 0 1 0" arch
fresh; edit "$PLAN/slices/s1.md" 's/^commit: 40 /commit: 45 /'; replan; ses "$TP" execution-2 execution "" "$H2" gaps=0; gate
expect "but not one to a commit's estimate alone, which the structure reading checks" 0
fresh; printf '\nMore.\n' >> "$PLAN/invariants.md"; replan; ses "$TP" execution-2 execution "" "$H2" gaps=0; rm -rf "$TP"/planning/sessions/review-*/plan.read; gate
opens "with no copy of the plan a lens read, a change cannot be told from none" "0 0 0 2 0" meta arch
fresh; printf '\nMore.\n' >> "$PLAN/invariants.md"; replan; ses "$TP" execution-2 execution "" "$H2" gaps=0; gate
opens "a change to invariants.md is arch's to re-read" "0 0 0 1 0" arch
fresh; slice s3 "after: s2" "commit: 10 more"; printf 's1\ns2\ns3\n' > "$PLAN/order"; replan; ses "$TP" execution-2 execution "" "$H2" gaps=0; gate
opens "so is a slice added" "0 0 0 1 0" arch

fi; section_end
if section execution; then
echo "the execution read"
fresh; rm -rf "$TP/planning/sessions/execution-1"; gate
opens "a plan nobody walked as its implementer cannot converge: each slice counts" "0 0 0 0 2" s1 s2
fresh; ses "$TP" execution-2 execution "" "$H" gaps=2; gapfiles "$TP" execution-2 2; gate
opens "the gaps an execution read of this plan found are the reading" "0 0 0 0 2" s1
for c in "gaps=0 2 s1" "done=yes 0 s1" "gaps=1 1 s9" "gaps=1 1 s1,s2"; do read -r g n sl <<< "$c"; fresh; rm -rf "$TP/planning/sessions/execution-1"
  ses "$TP" execution-2 execution "" "$H" "$g"; gapfiles "$TP" execution-2 "$n" "$sl"; gate; opens "a read that cannot be read as written ($c) counts for no slice" "0 0 0 0 2" s1 s2; done
fresh; printf '\nmore\n' >> "$PLAN/slices/s1.md"; replan; gate
opens "a read counts no more for a slice whose file changed, nor for the slices after it" "0 0 0 0 2" s1 s2
fresh; printf '\nmore\n' >> "$PLAN/slices/s2.md"; replan; gate
opens "and still for the ones before it" "0 0 0 0 1" s2; lacks "and still for the others" "slice s1"
fresh; ses "$TP" execution-2 execution "" "$H" gaps=2; gapfiles "$TP" execution-2 2 s2; gate
opens "a gap counts for the slice it is filed under" "0 0 0 0 2" s2
fresh; rm -rf "$TP/planning/sessions/execution-1"; ses "$TP" execution-2 execution "" "$H" gaps=0; printf 's2\n' > "$TP/planning/sessions/execution-2/assigned"; gate
opens "a read counts for the slices it was given to walk, and for no other" "0 0 0 0 1" s1
fresh; slice s3 "commit: 10 more"; printf 's1\ns2\ns3\n' > "$PLAN/order"; replan; ses "$TP" execution-2 execution "" "$H2" gaps=0
printf 's1\ns3\ns2\n' > "$PLAN/order"; replan; gate
is "a slice moved up in the order is walked again, and so are those after it" "$(reading executable)" 2
fresh; slice s3 "after: s2" "commit: 10 more"; printf 's1\ns2\ns3\n' > "$PLAN/order"; replan; gate
opens "a slice added at the end is walked, and the ones before it stand" "0 0 0 1 1" s3
fresh; slice s3 "after: s2" "commit: 10 more"; printf 's1\ns2\ns3\n' > "$PLAN/order"; replan; ses "$TP" reread-arch-1 reread arch "$H2"
ses "$TP" execution-2 execution "" "$H2" gaps=1; gapfiles "$TP" execution-2 1 s3; gate
opens "a case two slices declare is a gap of the later one" "0 0 0 0 1" s3
printf 's1\ns2\n' > "$PLAN/order"; rm "$PLAN/slices/s3.md"; replan; gate
opens "which one of them leaving the plan closes" "0 0 0 1 0" arch
fresh; printf 'gate.slice.lint=true\n' >> "$TP/topic.kv"; gate
opens "a change to the project's gates leaves every slice to walk again" "0 0 0 0 2" s1 s2
fresh; echo 'a rule' > "$T/t$N/rules.md"; printf 'rules=%s\n' "$T/t$N/rules.md" >> "$TP/topic.kv"; ses "$TP" execution-2 execution "" "$H" gaps=0
echo 'one more' >> "$T/t$N/rules.md"; gate
opens "and so does a change to what a rules file outside the repository says" "0 0 0 0 2" s1 s2
fresh; echo r > "$T/t$N/rules.md"; printf 'rules=%s\n' "$T/t$N/rules.md" >> "$TP/topic.kv"; chmod a-r "$T/t$N/rules.md"; ses "$TP" execution-2 execution "" "$H" gaps=0; gate; chmod u+r "$T/t$N/rules.md"
opens "a rules file that cannot be read leaves no execution read current" "0 0 0 0 2" s1 s2
fresh; ses "$TP" execution-2 execution "" "$H" gaps=0; chmod a-r "$TP/planning/sessions/execution-1/plan.read/context.md"; gate; chmod u+r "$TP/planning/sessions/execution-1/plan.read/context.md"
expect "a read whose copy of the plan cannot be read is not current, and the sound one after it still is" 0
fresh; printf '\nOne more sentence.\n' >> "$PLAN/context.md"; replan; gate
opens "and so does a change to what every slice rests on" "0 0 0 1 2" s1 s2
fresh; mkdir -p "$PLAN/inputs"; printf 'tol=0.1\n' > "$PLAN/inputs/fixture.txt"; replan; gate
opens "adding a frozen file under plan/ invalidates arch and every slice's execution read" "0 0 0 1 2" arch s1 s2
ses "$TP" reread-arch-1 reread arch "$H2"; ses "$TP" execution-2 execution "" "$H2" gaps=0; gate; expect "re-read and re-walked, it passes" 0
printf 'tol=0.01\n' > "$PLAN/inputs/fixture.txt"; replan; gate
opens "editing that frozen file invalidates arch and every slice again" "0 0 0 1 2" arch s1 s2
fresh; ses "$TP" execution-2 execution "" "$H" gaps=1; gapfiles "$TP" execution-2 1 s1 no; gate
expect "a gap that does not block is a note" 0
known() { printf '\n## Known open\n\n- %s: which limit comes first? Default: the file\n' "$1" >> "$PLAN/slices/s1.md"; }   # <the gap id the entry names>
fresh; ses "$TP" execution-2 execution "" "$H" gaps=1; gapfiles "$TP" execution-2 1 s1; known execution-2.1; gate
expect "a blocking gap the slice's Known open answers by its id is answered, and the entry leaves the slice walked" 0
run bash "$GATE" "$TP" report; lines "and the owner's report lists the entry" "s1&execution-2.1&Default"
fresh; ses "$TP" execution-2 execution "" "$H" gaps=1; gapfiles "$TP" execution-2 1 s1; known execution-2.9; gate
opens "an entry that names another gap answers nothing" "0 0 0 0 1" s1
fresh; ses "$TP" execution-2 execution "" "$H" gaps=1; gapfiles "$TP" execution-2 1 s1; printf '\nmore\n' >> "$PLAN/slices/s2.md"; replan; gate
opens "a gap answered only in another slice stays open: its implementer reads its own slice" "0 0 0 0 2" s1 s2
known execution-2.1; gate; opens "and the entry in its own Known open answers it" "0 0 0 0 1" s2

fi; section_end
if section report; then
echo "the owner's report"
fresh; ses "$TP" review-arch-1 review arch "$H" finding.arch-1=blocking finding.arch-2=blocking; finding "$TP" review-arch-1 arch-1 "s2 uses what s1 does not define"
ses "$TP" review-arch-2 review arch "$H" finding.arch-1=blocking; finding "$TP" review-arch-2 arch-1 "the change drops the guard s3 relies on"
ses "$TP" reread-arch-1 reread arch "$H" closed.arch-1=fixed closed.arch-2=refuted
run bash "$GATE" "$TP" report
lines "the report names the plan, how each blocking finding was closed, what each session that raised it says it is, and the notes" \
  "$H" "arch-1&fixed&reread-arch-1&(about: the whole plan)" "arch-2&refuted&reread-arch-1" "review-arch-1&s2 uses what s1 does not define" \
  "review-arch-2&the change drops the guard s3 relies on" "review-red-1&a note about wording"
printf 's1\ns2' > "$PLAN/order"; run bash "$GATE" "$TP" report
lines "an order file without a trailing newline still lists its last slice in the report" "execution read of slice s2"

fi; section_end
if section converge; then
echo "converge.sh"
fresh; run bash "$CONVERGE" "$TP" D-1; expect "a decision that does not carry the plan's hash is not the signature" 2
printf '| D-2 | brief 3 §1 | "signed, plan %s" | — | — | — | proposed |\n' "$H" >> "$TP/planning/decisions.md"
run bash "$CONVERGE" "$TP" D-2; expect "nor is a row the owner has not signed" 2
edit "$TP/planning/decisions.md" '/^| D-2 /s/proposed/signed/'
run bash "$CONVERGE" "$TP" D-2; expect "with the signature and every reading at 0 the plan converges" 0
cmp -s "$TP/planning/converged/order" "$PLAN/order" && ok "a copy of the plan that converged is kept" || no "a copy of the plan that converged is kept"
is "plan.converged carries the hash and signature" "$(sed -n '/^time:/!p' "$TP/plan.converged" | tr '\n' ' ')" "hash: $H signed: planning/decisions.md D-2 "
run bash "$ROOT/contract/plan_check.sh" converged "$TP"; expect "and the contract's check agrees" 0
fresh; printf '| D-2 | brief 3 §1 | "signed, plan %s" | — | — | — | signed |\n' "$H" >> "$TP/planning/decisions.md"; rm -rf "$TP/planning/sessions/execution-1"
run bash "$CONVERGE" "$TP" D-2; expect "a signature does not converge a plan whose gate is not at 0" 1
[ ! -e "$TP/plan.converged" ] && ok "and nothing is written" || no "and nothing is written"

fi; section_end
if section amendment; then
echo "an amendment"
# the plan converged; delivery completed s1 and handed the plan back; the author added a slice
fresh; printf 'cause: owner\nbase: %s\ntip: %s\ndone: \n\nwhy\n' "$BESIDE" "$BESIDE" > "$TP/plan.amend"; gate
expect "plan.amend with no plan.converged is refused" 2
amended; edit "$TP/plan.amend" '/^tip: /d'; gate
expect "and so is one that does not say where the topic branch stands" 2
amended; gate
opens "an amendment needs its own review, and a read of each slice whose inputs changed" "0 0 0 1 1" diff s3
CLOCK=1500; ses "$TP" review-diff-0 review diff "$H2"; ses "$TP" execution-0 execution "" "$H2" gaps=0; CLOCK=3000; gate
opens "a review dated before the convergence does not count; a read of these inputs does" "0 0 0 1 0" diff
ses "$TP" review-diff-1 review diff "$H2"; ses "$TP" execution-2 execution "" "$H2" gaps=0; gate
expect "with both, the amended plan can go to the owner" 0
amended; ses "$TP" review-diff-1 review diff "$H2" finding.diff-1=blocking; ses "$TP" execution-2 execution "" "$H2" gaps=0; gate
opens "the difference review's blocking finding is open until its own re-read closes it" "0 0 0 1 0" diff-1
ses "$TP" reread-diff-1 reread diff "$H2" closed.diff-1=fixed; gate; expect "and closed when it does" 0
amended; ses "$TP" review-diff-1 review diff "$H2"; printf '\nmore\n' >> "$PLAN/slices/s3.md"; replan; ses "$TP" execution-2 execution "" "$H2" gaps=0; gate
opens "any change after the difference was reviewed needs its re-read" "0 0 0 1 0" diff
amended; printf '\nchanged\n' >> "$PLAN/slices/s1.md"; replan; ses "$TP" review-diff-1 review diff "$H2"; ses "$TP" execution-2 execution "" "$H2" gaps=0; gate
opens "an amendment that changes a completed slice is counted" "0 0 1 0 0" s1
amended; printf 's3\ns1\ns2\n' > "$PLAN/order"; edit "$PLAN/slices/s3.md" '/^after: s2$/d'; replan
ses "$TP" review-diff-1 review diff "$H2"; ses "$TP" execution-2 execution "" "$H2" gaps=0; gate
opens "so is one that puts a new slice ahead of a completed one" "0 0 1 0 0" s1
amended; printf 'cause: implementer\nbase: %s\ntip: %s\ndone: s1\nopen: s2\n\nwhy\n' "$BESIDE" "$BESIDE" > "$TP/plan.amend"; printf 's1\ns3\ns2\n' > "$PLAN/order"; edit "$PLAN/slices/s3.md" '/^after: s2$/d'; replan
ses "$TP" review-diff-1 review diff "$H2"; ses "$TP" execution-2 execution "" "$H2" gaps=0; gate
opens "and one that puts a new slice ahead of the slice under way" "0 0 1 0 0" s2
amended; CLOCK=1500; ses "$TP" review-diff-0 review diff "$H" finding.diff-1=note; CLOCK=3000
ses "$TP" review-diff-1 review diff "$H2" finding.diff-1=blocking; ses "$TP" execution-2 execution "" "$H2" gaps=0; gate
opens "a finding number from before the convergence used again is counted" "0 0 0 1 0" diff-1
amended; ses "$TP" review-diff-1 review diff "$H2"; ses "$TP" execution-2 execution "" "$H2" gaps=0; rm -rf "$TP/planning/converged"; gate
opens "with no copy of the plan that converged, the completed slices cannot be compared" "0 0 1 0 0"
# the branch got commits: a pin of its own at its tip, and on it an anchor of the line the branch wrote
amended; git -C "$REPO" worktree add -q --detach "$T/tip$N" "$TIP1"; bash "$ANCHOR" pin "$TP" tip "$T/tip$N" > /dev/null
A2=$(bash "$ANCHOR" add "$TP" tip src/a.c 4 4 return > /dev/null && cut -f1 "$TP/plan/anchors" | tail -1)
printf '| F-3 | on the branch limit() returns 12 | sed -n 4p src/a.c | %s |\n' "$A2" >> "$TP/planning/facts.md"
edit "$TP/plan.amend" "s/^tip: .*/tip: $TIP1/"; replan
ses "$TP" review-diff-1 review diff "$H2"; ses "$TP" execution-2 execution "" "$H2" gaps=0; ses "$TP" verify-2 verify "" "$H2" F-3=verified; assign "$TP" verify-2 F-3; gate
expect "an anchor of the branch's own pin is checked against the branch's tip, the others against where it starts" 0
edit "$TP/plan.amend" "s/^tip: .*/tip: $TIP2/"; gate
opens "and is counted once the branch has changed its region" "1 0 0 0 0" "$A2"
amended; ses "$TP" review-diff-1 review diff "$H2"; ses "$TP" execution-2 execution "" "$H2" gaps=0
edit "$TP/plan.amend" "s/^base: .*/base: $CHANGED/"; git -C "$REPO" update-ref refs/heads/moved "$CHANGED"; gate
opens "in an amendment the anchors are checked against the commit the branch now starts from" "1 0 0 0 0" "$A1"
# the author moves the pin there: the changed region is registered anew, and the fact that rests on it is unverified again
bash "$ANCHOR" rm "$TP" "$A1" > /dev/null; bash "$ANCHOR" repin "$TP" product "$CHANGED" > /dev/null
A2=$(bash "$ANCHOR" add "$TP" product src/a.c 2 5 limit > /dev/null && cut -f1 "$TP/plan/anchors")
edit "$TP/planning/facts.md" "/^| F-1 /s/| $A1 |/| $A2 |/"; replan
ses "$TP" review-diff-2 review diff "$H2"; ses "$TP" execution-3 execution "" "$H2" gaps=0; gate
opens "a fact whose anchor changed under it is unverified until a verifier reads it again, while the anchors themselves hold" "1 0 0 0 0" F-1
ses "$TP" verify-2 verify "" "$H2" F-1=verified; assign "$TP" verify-2 F-1; gate; expect "and verified once one has" 0
printf 's2\ns3\n' > "$TP/planning/sessions/execution-3/assigned"; run bash "$GATE" "$TP" report   # as the dispatcher assigns them: a completed slice is not walked
lines "the report of an amendment says of a completed slice that it was not read again, not that its read is missing" "slice s1&completed"
printf '| D-3 | brief 4 §1 | "signed, plan %s" | — | — | — | signed |\n' "$H2" >> "$TP/planning/decisions.md"
run bash "$CONVERGE" "$TP" D-3; expect "converging an amendment" 0
[ ! -e "$TP/plan.amend" ] && [ "$(sed -n 's/^hash: //p' "$TP/plan.converged")" = "$H2" ] && ok "removes plan.amend and records the new hash" || no "removes plan.amend and records the new hash"
gate; expect "signed and not handed back since, the amended plan reads as it was signed" 0
printf 'implementer.model=other\n' >> "$TP/topic.kv"
run bash "$GATE" "$TP" report
lines "after convergence, report keeps the amendment's diff scope and completed slices" "diff: read to the end (review-diff-2)" "slice s1&completed"
is "and does not fall back to initial meta/red/arch lenses" "$(grep -c '  meta:' <<< "$OUT")" "0"
rm "$TP/planning/converged.kv"; run bash "$GATE" "$TP" report
expect "a legacy converged amendment without converged.kv is refused rather than silently switching lenses" 2 "converged.kv"
git -C "$REVIEW" checkout -q --detach "$FIRST"          # the review checkout back on the pin the other topics hold

fi; section_end
if section dispatch; then
echo "dispatch.sh"
C="$XDG_CONFIG_HOME/workflows"; mkdir -p "$C/backends"
cp "$ROOT/runner/self-check/fake.kv" "$ROOT/runner/self-check/fake.hooks.json" "$C/backends/"
printf 'poll=0.3\nheartbeat_fresh=2\nidle_limit=6\ntime_limit=60\ntmux_socket=%s\n' "$SOCK" > "$C/runner.kv"
sessions_of() { ls "$TP/planning/sessions" | grep "^$1" | tr '\n' ' '; }
entry() { awk -v s="- $2:" 'index($0, s) == 1 { p = 1; print; next } /^- / { p = 0 } p' "$1"; }   # <input> <slice>: what it says of that slice, walked before
fresh; rm -rf "$TP/planning/sessions/verify-1"
cat > "$T/scenario" <<'EOF'
turn() { result status=done F-1=verified F-2=verified; end_turn; }
EOF
run bash "$DISPATCH" "$TP" verify F-1 F-2; expect "a verifier is dispatched, does its step and is done" 0 "verify-1 done"
D="$TP/planning/sessions/verify-1"
is "what was asked is on record: the kind, the plan it read, the facts at their present text" "$(sed -n 's/^kind=//p;s/^plan=//p' "$D/dispatch.kv" | tr '\n' ' ')$(cut -f1 "$D/assigned" | tr '\n' ' ')$(cut -f2 "$D/assigned" | sed -n 1p)" "verify $H F-1 F-2 $(fp_of "$TP" F-1)"
filled "$D/input.1.md" verify.md ROWS="F-1 F-2" FACTS="$TP/planning/facts.md" && ! grep -qE '\{[A-Z_]+\}' "$D/input.1.md" \
  && ok "its input is the prompt with every slot filled" || no "its input is the prompt with every slot filled"
tmux -L "$SOCK" has-session -t "=$(sed -n 's/^name=//p' "$D/session.kv")" 2>/dev/null && no "the finished session is ended" || ok "the finished session is ended"
told_turn_end "$D/input.1.md" && ok "its input ends with the runner's turn-end constraint" || no "its input ends with the runner's turn-end constraint"
gate; expect "and the gate counts what it wrote" 0
cat > "$T/scenario" <<'EOF'
turn() { mkdir -p "$DIR/findings"; printf 'title: a premise nobody verified\n\nbody\n' > "$DIR/findings/meta-7.md"; result status=done finding.meta-7=blocking; end_turn; }
EOF
run bash "$DISPATCH" "$TP" review meta; expect "a review is dispatched" 0 "review-meta-2 done"
D="$TP/planning/sessions/review-meta-2"
filled "$D/input.1.md" findings-form.md LENS=meta NEXT=1 && ! grep -qE '\{[A-Z_]+\}' "$D/input.1.md" && ok "its input tells it how a finding is written, for its own lens" || no "its input tells it how a finding is written, for its own lens"
gate; opens "its blocking finding is open" "0 0 0 1 0" meta-7
cat > "$T/scenario" <<'EOF'
turn() { result status=done closed.meta-7=fixed; end_turn; }
EOF
run bash "$DISPATCH" "$TP" reread meta; expect "its re-read is dispatched" 0 "reread-meta-1 done"
D="$TP/planning/sessions/reread-meta-1"
filled "$D/input.1.md" reread.md OWNS='`context.md`' && ok "it is told the part of the plan its lens answers for" || no "it is told the part of the plan its lens answers for"
grep -q "review-meta-2/findings/meta-7.md" "$D/input.1.md" && filled "$D/input.1.md" findings-form.md LENS=meta NEXT=8 && grep -q "review-meta-2/plan.read" "$D/input.1.md" \
  && ok "its input names the findings to judge, the copy to compare with and its next finding's number" || no "its input names the findings to judge, the copy to compare with and its next finding's number"
grep -qF "$TP/planning/design.md" "$D/input.1.md" && ! grep -qF "plan.amend" "$D/input.1.md" \
  && ok "a meta re-read receives design.md for the owner's words and forks" || no "a meta re-read receives design.md for the owner's words and forks"
gate; expect "and closes the finding" 0
cat > "$T/scenario" <<'EOF'
turn() { result status=done; end_turn; }
EOF
run bash "$DISPATCH" "$TP" reread meta; expect "a lens re-read once more" 0 "reread-meta-2 done"
! grep -q "meta-7.md" "$TP/planning/sessions/reread-meta-2/input.1.md" && ok "is not given the finding closed at its present inputs" || no "is not given the finding closed at its present inputs"
cat > "$T/scenario" <<'EOF'
turn() { result status=done gaps=0; end_turn; }
EOF
rm -rf "$TP/planning/sessions/execution-1"
run bash "$DISPATCH" "$TP" execution; expect "the execution read is dispatched" 0 "execution-1 done"
grep -q "^s1$" "$TP/planning/sessions/execution-1/input.1.md" && grep -q "^s2$" "$TP/planning/sessions/execution-1/input.1.md" && ok "it is told to walk every slice, in order" || no "it is told to walk every slice, in order"
refuses "with every slice walked at its present inputs, no execution read is sent" execution
printf '\nmore\n' >> "$PLAN/slices/s2.md"
run bash "$DISPATCH" "$TP" execution; expect "a slice that changed is walked again" 0 "execution-2 done"
E="$TP/planning/sessions/execution-2/input.1.md"
grep -q "^s2$" "$E" && ! grep -q "^s1$" "$E" && [ "$(entry "$E" s2 | grep -c "execution-1/plan.read")" = 1 ] && grep -qF "$PLAN/order" "$E" \
  && ok "alone, against the copy its last walk read, with case names checked across every slice" || no "alone, against the copy its last walk read, with case names checked across every slice"
fresh; S="$TP/planning/sessions"; for r in 2 3; do ses "$TP" execution-$r execution "" "$H" gaps=1; gapfiles "$TP" execution-$r 1; done; printf 's1\n' > "$S/execution-3/assigned"
printf '\nmore\n' >> "$PLAN/slices/s1.md"; H4=$(hash_of "$TP")
run bash "$DISPATCH" "$TP" execution; expect "a slice its last walk left gaps on is walked again once it changed" 0 "execution-4 done"
E="$S/execution-4/input.1.md"; is "against the copy that walk read, with the gaps it filed there" "$(entry "$E" s1 | grep -c "execution-3/plan.read") $(entry "$E" s1 | grep -c execution-3/gaps/1.md) $(entry "$E" s1 | grep -c execution-2/)" "1 1 0"
is "a slice that walk was not given, against the last one that was, without the gap filed under another slice" "$(entry "$E" s2 | grep -c "execution-2/plan.read") $(entry "$E" s2 | grep -c /gaps/)" "1 0"
printf '\nmore\n' >> "$PLAN/slices/s1.md"; run bash "$DISPATCH" "$TP" execution; expect "and walked once more" 0 "execution-5 done"
is "then against the copy the last walk read, with its gaps: none" "$(entry "$S/execution-5/input.1.md" s1 | grep -c /gaps/) $(entry "$S/execution-5/input.1.md" s1 | grep -c "execution-4/plan.read")" "0 1"
fresh; S="$TP/planning/sessions"; ses "$TP" execution-2 execution "" "$H" gaps=1; gapfiles "$TP" execution-2 1 s1; printf '\nmore\n' >> "$PLAN/slices/s1.md"
printf 'turn() { result status=done gaps=1; end_turn; }\n' > "$T/scenario"; run bash "$DISPATCH" "$TP" execution; printf '\nmore\n' >> "$PLAN/slices/s1.md"
printf 'turn() { result status=done gaps=0; end_turn; }\n' > "$T/scenario"; run bash "$DISPATCH" "$TP" execution
is "past a read that cannot be read, the gaps of the last sound walk are given" "$(entry "$S/execution-4/input.1.md" s1 | grep -c execution-2/gaps/1.md)" 1
fresh; S="$TP/planning/sessions"; echo r > "$T/t$N/rules.md"; printf 'rules=%s\n' "$T/t$N/rules.md" >> "$TP/topic.kv"; ses "$TP" execution-2 execution "" "$H" gaps=0; echo s > "$T/t$N/rules.md"
run bash "$DISPATCH" "$TP" execution; is "rules that changed have each slice walked whole, with no copy to compare" "$(entry "$S/execution-3/input.1.md" s1 | grep -c plan.read)" 0
filled "$S/execution-3/input.1.md" execution.md RULES="$T/t$N/rules.md" && ok "and the read is given the project's rules file" || no "and the read is given the project's rules file"
run bash "$DISPATCH" "$TP" review arch; filled "$S/review-arch-2/input.1.md" review-arch.md RULES="$T/t$N/rules.md" && ok "as is the architecture review, to hold what the plan fixes against" || no "as is the architecture review, to hold what the plan fixes against"
printf 'turn() { result status=done; end_turn; }\n' > "$T/scenario"; run bash "$DISPATCH" "$TP" reread arch
! grep -qF "design.md" "$S/reread-arch-1/input.1.md" && ! grep -qF "plan.amend" "$S/reread-arch-1/input.1.md" && ok "an architecture re-read receives neither design.md nor plan.amend" || no "an architecture re-read receives neither design.md nor plan.amend"
chmod a-r "$T/t$N/rules.md"; refuses "nor is an execution read sent while the rules file cannot be read" execution; chmod u+r "$T/t$N/rules.md"
fresh; printf '\nmore\n' >> "$PLAN/slices/s1.md"; H3=$(hash_of "$TP")
cat > "$T/scenario" <<'EOF'
turn() { result status=done; end_turn; }
EOF
run bash "$DISPATCH" "$TP" review red; expect "a review of a plan that changed" 0 "done"
cmp -s "$(ls -d "$TP"/planning/sessions/review-red-* | tail -1)/plan.read/slices/s1.md" "$PLAN/slices/s1.md" && ok "keeps a copy of the plan it read" || no "keeps a copy of the plan it read"
mkdir -p "$T/tree"; ln -s "$ROOT/contract" "$T/tree/contract"; ln -s "$ROOT/runner" "$T/tree/runner"; cp -R "$HERE" "$T/tree/planning-workflow"
echo "Read {SOMETHING_ELSE} too." >> "$T/tree/planning-workflow/prompts/review-red.md"
run bash "$T/tree/planning-workflow/dispatch.sh" "$TP" review red; expect "a prompt with a slot nothing fills is not sent" 2 "SOMETHING_ELSE"
fresh; echo 'gate.slice.lint=./tools/lint.sh ${GATE_BASE}..${GATE_HEAD} {PLAN}' >> "$TP/topic.kv"
cat > "$T/scenario" <<'EOF'
turn() { result status=done gaps=0; end_turn; }
EOF
run bash "$DISPATCH" "$TP" execution; expect "a project's own text with braces in it is passed on, not taken for a slot" 0 "done"
grep -qF './tools/lint.sh ${GATE_BASE}..${GATE_HEAD} {PLAN}' "$(ls -d "$TP"/planning/sessions/execution-* | tail -1)/input.1.md" && ok "as it is written" || no "as it is written"
fresh; rm -rf "$TP/planning/sessions/review-red-1"
cat > "$T/scenario" <<'EOF'
turn() { result status=blocked; end_turn; }
EOF
run bash "$DISPATCH" "$TP" review red; expect "a session that could not do its work is reported as such" 4 "status=blocked"
gate; opens "and is no result" "0 0 0 1 0" red
fresh; rm -rf "$TP/planning/sessions/review-arch-1"
refuses "a lens with no review has nothing to re-read" reread arch
fresh
cat > "$T/scenario" <<'EOF'
turn() { result status=done; end_turn; }
EOF
printf 'parallel.fake=3\n' >> "$C/runner.kv"
for lens in meta red arch; do ( bash "$DISPATCH" "$TP" review "$lens" > "$T/par.$lens" 2>&1 ) & done; wait
printf 'poll=0.3\nheartbeat_fresh=2\nidle_limit=6\ntime_limit=60\ntmux_socket=%s\n' "$SOCK" > "$C/runner.kv"
is "three reviews dispatched at once each finish" "$(cat "$T/par.meta" "$T/par.red" "$T/par.arch" | grep -c ' done$')" 3
is "and each keeps a whole copy of the plan it read" "$(for l in meta red arch; do ls -A "$TP/planning/sessions/review-$l-2/plan.read" | tr '\n' ' '; done)" "$(printf 'anchors context.md invariants.md order pins slices %.0s' 1 2 3)"
[ -s "$TP/planning/sessions/review-arch-2/input.1.md" ] && ! filled "$TP/planning/sessions/review-arch-2/input.1.md" review-arch.md RULES="" && ok "a project with no rules file has its architecture review told so" || no "a project with no rules file has its architecture review told so"
fresh; rm -rf "$TP/planning/sessions/verify-1"
cat > "$T/scenario" <<'EOF'
turn() { c="$DIR/../attempts"; n=$(cat "$c" 2>/dev/null || echo 0); echo $((n + 1)) > "$c"; [ "$n" -ge 1 ] || quit; result status=done F-1=verified; end_turn; }
EOF
run bash "$DISPATCH" "$TP" verify F-1; expect "a step that fails is run again in a fresh session" 0 "verify-1 failed dead" "verify-2 done"
is "which records that it is the second attempt" "$(sed -n 's/^attempt=//p' "$TP/planning/sessions/verify-2/dispatch.kv")" 2
cat > "$T/scenario" <<'EOF'
turn() { quit; }
EOF
mkdir -p "$T/lax"; printf '#!/bin/sh\n[ $# -eq 1 ] && [ -d "$1" ] && exit 0\nexec /bin/mkdir "$@"\n' > "$T/lax/mkdir"; chmod +x "$T/lax/mkdir"   # as a mkdir that lost the race to make a directory may answer
run env PATH="$T/lax:$PATH" bash "$DISPATCH" "$TP" verify F-2; expect "three times at most" 1
is "each attempt in a directory of its own, whatever the host's mkdir says of one that is there" "$(sessions_of verify)" "verify-1 verify-2 verify-3 verify-4 verify-5 "
cat > "$T/scenario" <<'EOF'
turn() { say "API Error: 529 Overloaded"; end_turn; }
EOF
run bash "$DISPATCH" "$TP" verify F-2; expect "a step handed back is reported as that, and not run again" 3 "overloaded"
is "its session is kept" "$(tmux -L "$SOCK" has-session -t "=$(sed -n 's/^name=//p' "$TP/planning/sessions/verify-6/session.kv")" 2>/dev/null && echo kept)" "kept"
bash "$ROOT/runner/run.sh" stop "$TP/planning/sessions/verify-6" > /dev/null 2>&1
refuses "an unknown lens is refused" review style
refuses "a fact that is not in the table is refused" verify F-9
edit "$TP/planning/facts.md" "/^| F-1 /s/| $A1 |/| nowhere-1 |/"
refuses "and so is one that lists an anchor nobody registered" verify F-1
fresh; edit "$TP/topic.kv" '/^red\./d'
refuses "a role topic.kv does not configure is refused" review red
fresh; : > "$TP/plan/pins"
refuses "with no review checkout of the product repository nothing is dispatched" review meta
fresh; git init -q "$T/other"; git -C "$T/other" commit -q --allow-empty -m first
git -C "$REPO" worktree add -q --detach "$T/second" "$FIRST"
{ printf 'other\t%s\t%s\n' "$T/other" "$(git -C "$T/other" rev-parse HEAD)"; cat "$TP/plan/pins"; printf 'second\t%s\t%s\n' "$T/second" "$FIRST"; } > "$T/pins" && mv "$T/pins" "$TP/plan/pins"
cat > "$T/scenario" <<'EOF'
turn() { result status=done; end_turn; }
EOF
run bash "$DISPATCH" "$TP" review meta
is "the session works in the first pin of the product repository: not in another repository's listed before it, nor in a later one" "$RC $(sed -n 's/^cwd=//p' "$TP"/planning/sessions/review-meta-2/session.kv)" "0 $REVIEW"
fresh; printf 'changed\n' >> "$REVIEW/src/a.c"
refuses "nor while a pin's checkout has a tracked file changed" verify F-1
git -C "$REVIEW" checkout -q -- src/a.c; git -C "$REVIEW" commit -q --allow-empty -m moved
refuses "nor while it stands on another commit" execution
git -C "$REVIEW" checkout -q --detach "$FIRST"
amended
cat > "$T/scenario" <<'EOF'
turn() { result status=done; end_turn; }
EOF
refuses "in an amendment the one lens is the difference review" review meta
run bash "$DISPATCH" "$TP" review diff; expect "which is dispatched with the plan that converged to compare against" 0 "review-diff-1 done"
grep -qF "$TP/planning/converged" "$TP/planning/sessions/review-diff-1/input.1.md" && grep -q "$TP/plan.amend" "$TP/planning/sessions/review-diff-1/input.1.md" && ok "its input names both plans and why the plan came back" || no "its input names both plans and why the plan came back"
cat > "$T/scenario" <<'EOF'
turn() { result status=done gaps=0; end_turn; }
EOF
run bash "$DISPATCH" "$TP" execution; expect "the amendment's execution read is dispatched" 0 "done"
E=$(ls -d "$TP"/planning/sessions/execution-* | tail -1)
grep -q "^s3$" "$E/input.1.md" && ! grep -q "^s1$" "$E/input.1.md" && ! grep -q "^s2$" "$E/input.1.md" && ok "it walks the slices that changed or are new, and no other" || no "it walks the slices that changed or are new, and no other"
amended; printf '\nMore.\n' >> "$PLAN/invariants.md"
run bash "$DISPATCH" "$TP" execution; expect "so does a change to invariants.md" 0 "done"
E=$(ls -d "$TP"/planning/sessions/execution-* | tail -1)
grep -q "^s2$" "$E/input.1.md" && grep -q "^s3$" "$E/input.1.md" && ! grep -q "^s1$" "$E/input.1.md" && ok "every slice not yet completed is walked again" || no "every slice not yet completed is walked again"
amended; CLOCK=1500; ses "$TP" review-diff-0 review diff "$H" finding.diff-3=blocking; CLOCK=3000; ses "$TP" review-diff-1 review diff "$H2"
run bash "$DISPATCH" "$TP" reread diff; expect "an amendment's re-read is dispatched" 0 "done"
E=$(ls -d "$TP"/planning/sessions/reread-diff-* | tail -1)
! grep -q "review-diff-0" "$E/input.1.md" && filled "$E/input.1.md" findings-form.md LENS=diff NEXT=4 && ok "with the findings since the convergence to judge, and numbers that go on from every earlier one" || no "with the findings since the convergence to judge, and numbers that go on from every earlier one"
grep -qF "$TP/plan.amend" "$E/input.1.md" && ! grep -qF "design.md" "$E/input.1.md" && ok "an amendment re-read receives plan.amend and not design.md" || no "an amendment re-read receives plan.amend and not design.md"
amended; rm -rf "$TP/planning/converged"
refuses "a difference review with no copy of the plan that converged is refused" review diff
amended; edit "$TP/plan.amend" "s/^base: .*/base: $BESIDE/; s/^tip: .*/tip: $BESIDE/"
refuses "in an amendment nothing is sent while no pin stands where the topic branch does, though the branch has no commit of its own" review diff
bash "$ANCHOR" repin "$TP" product "$BESIDE" > /dev/null; run bash "$DISPATCH" "$TP" review diff; expect "with the pin moved there, the session is dispatched" 0 "done"
git -C "$REVIEW" checkout -q --detach "$FIRST"
amended; edit "$TP/plan.amend" "s/^tip: .*/tip: $TIP1/"
git -C "$REPO" worktree add -q --detach "$T/tip$N" "$TIP1"; bash "$ANCHOR" pin "$TP" at-tip "$T/tip$N" > /dev/null
refuses "once the branch has commits nothing is sent until the pin tip stands at its tip, whatever other pin does" review diff
bash "$ANCHOR" pin "$TP" tip "$T/tip$N" > /dev/null
run bash "$DISPATCH" "$TP" review diff; expect "with one there, the session is dispatched" 0 "done"
is "and works in that pin's checkout" "$(sed -n 's/^cwd=//p' "$TP/planning/sessions/review-diff-1/session.kv")" "$T/tip$N"
edit "$TP/plan.amend" "s/^tip: .*/tip: $TIP2/"
refuses "and nothing is sent once the branch has gone on from where that pin stands" reread diff

fi; section_end
if section monitor; then
echo "monitor.sh"
MON="$HERE/monitor.sh"
SELF_START=$(bash -c '. "$1/runner/lib/platform.sh"; plat_starttime "$2"' _ "$ROOT" $$)
# the clock the panel reads, which a case can pin: `date +%s` adds the seconds in $T/clock
mkdir -p "$T/bin"; echo 0 > "$T/clock"
printf '#!/bin/sh\nif [ "$#" -eq 1 ] && [ "$1" = +%%s ]; then echo $(( $(/bin/date +%%s) + $(cat "%s/clock") )); else exec /bin/date "$@"; fi\n' "$T" > "$T/bin/date"; chmod +x "$T/bin/date"
NOWP=$(date +%s)
frame() { run env PATH="$T/bin:$PATH" bash "$MON" "$TP" --once; }
state_is() { sed -n '1s/^state=\([^ ]*\).*/\1/p' <<< "$OUT"; }
reason_is() { sed -n '1s/^state=[^ ]* reason=//p' <<< "$OUT"; }
live() { # <session> <state>: the runner's record of that session of TP, its pane this shell
  printf 'state=%s\nrole=verifier\nbackend=fake\nmodel=m\nname=topic-x-%s\nsocket=/tmp/sock\npane_pid=%s\npane_start=%s\nserver_pid=%s\nserver_start=%s\nstep_t=%s\nheld_t=%s\nquiet_t=\nstep=1\n' \
    "$2" "$1" $$ "$SELF_START" $$ "$SELF_START" "$((NOWP - 600))" "$((NOWP - 60))" > "$TP/planning/sessions/$1/session.kv"
}
N=$((N + 1)); TP="$T/t$N/topic-x"; mkdir -p "$TP"; cp "$G/topic.kv" "$TP/"; frame
is "a topic nothing was written for is not started" "$(state_is)" NOT_STARTED
TP=$G; frame; is "a plan every reading of which is 0 waits for the owner's signature" "$(state_is) $(reason_is)" "NEEDS_OWNER sign"
fresh; printf 'hash: %s\ntime: 1\nsigned: planning/decisions.md D-1\n' "$H" > "$TP/plan.converged"; frame
is "signed, it has converged, and its closing rounds are no longer counted" "$(state_is) $(grep -c 'round 1 of 2' <<< "$OUT")" "CONVERGED 0"
cp "$PLAN/slices/s2.md" "$T/s2"; printf '\nmore\n' >> "$PLAN/slices/s2.md"; frame; cat "$T/s2" > "$PLAN/slices/s2.md"
is "changed after it was signed, it has not" "$(state_is)" AUTHORS_TURN
printf 'cause: implementer\nbase: %s\ntip: %s\ndone: s1\n\nwhy\n' "$BESIDE" "$BESIDE" > "$TP/plan.amend"; frame
is "handed back, it is amended" "$(state_is)" AMENDMENT
fresh; rm -rf "$TP/planning/sessions/verify-1"; frame
is "facts nobody verified are the author's turn" "$(state_is)" AUTHORS_TURN
ses "$TP" verify-2 verify "" "$H"; rm "$TP/planning/sessions/verify-2/outcome.kv"; live verify-2 running; frame
is "while a verifier works, it is at work" "$(state_is)" RUNNING
printf '%s\n' '| D-2 | brief 2 §1 | "?" | — | — | — | proposed |' >> "$TP/planning/decisions.md"
mkdir -p "$TP/planning/briefs"; printf '# Brief 2 — choice\n' > "$TP/planning/briefs/02.md"; printf '# Overview\n' > "$TP/planning/briefs/zz-overview.md"
perl -e 'utime(time + 5, time + 5, $ARGV[0])' "$TP/planning/briefs/zz-overview.md"; frame
is "but what waits for the owner comes first" "$(state_is) $(reason_is)" "NEEDS_OWNER brief"
is "matching the brief by heading rather than newest file mtime" "$(grep -c 'briefs/02.md' <<< "$OUT") $(grep -c 'zz-overview.md' <<< "$OUT")" "1 0"
edit "$TP/planning/decisions.md" '/^| D-2 /s/brief 2/brief 99/'; frame
is "an unmatched brief links decisions.md alone" "$(grep -c 'planning/briefs/' <<< "$OUT") $(grep -c 'planning/decisions.md' <<< "$OUT")" "0 1"
edit "$TP/planning/decisions.md" '/^| D-2 /d'; rm -rf "$TP/planning/briefs"
fits "$OUT" && ok "every line keeps to 74 columns, but the command that attaches to a session" || no "every line keeps to 74 columns, but the command that attaches to a session"
is "which is whole" "$(grep -c "attach -r -t '=topic-x-verify-2'" <<< "$OUT")" 1
echo $(( ( $(/bin/date +%s) / 60 + 1) * 60 + 10 - $(/bin/date +%s) )) > "$T/clock"; NOWP=$(( $(/bin/date +%s) + $(cat "$T/clock") ))
live verify-2 running; frame; F1=$OUT
echo $(( $(cat "$T/clock") + 20 )) > "$T/clock"; frame; echo 0 > "$T/clock"
is "two frames of a quiet topic, 20 seconds apart within a minute, are the same bytes" "$OUT" "$F1"
live verify-2 held; frame
is "a session handed back needs the owner" "$(state_is) $(reason_is)" "NEEDS_OWNER handed_back"
fresh; rm -rf "$TP/planning/sessions/verify-1"; ses "$TP" verify-2 verify "" "$H"; printf 'attempt=3\n' >> "$TP/planning/sessions/verify-2/dispatch.kv"
printf 'step=1\nstatus=failed\nreason=dead\nt=%s\n' "$CLOCK" > "$TP/planning/sessions/verify-2/outcome.kv"; frame
is "so does a kind of session that failed its third attempt" "$(state_is) $(reason_is)" "NEEDS_OWNER broken"
edit "$TP/planning/sessions/verify-2/dispatch.kv" 's/^attempt=3$/attempt=1/'; frame
is "one that failed an attempt before its third is the author's to send again" "$(state_is)" AUTHORS_TURN
fresh; for r in 9 10; do ses "$TP" verify-$r verify "" "$H"; printf 'attempt=3\n' >> "$TP/planning/sessions/verify-$r/dispatch.kv"; done
printf 'step=1\nstatus=failed\nreason=dead\nt=%s\n' "$CLOCK" > "$TP/planning/sessions/verify-9/outcome.kv"; frame
is "nor is a kind broken whose latest session, its tenth, did its work on a third attempt, whatever its ninth did" "$(state_is) $(reason_is)" "NEEDS_OWNER sign"
fresh; ses "$TP" review-arch-2 review arch "$H"; printf 'attempt=3\n' >> "$TP/planning/sessions/review-arch-2/dispatch.kv"
printf 'step=1\nstatus=failed\nreason=dead\nt=%s\n' "$CLOCK" > "$TP/planning/sessions/review-arch-2/outcome.kv"; ses "$TP" review-red-2 review red "$H"; frame
is "a lens whose latest review failed its third attempt is broken, whatever another lens did since" "$(state_is) $(reason_is)" "NEEDS_OWNER broken"
fresh; ses "$TP" verify-2 verify "" "$H" F-1=disputed; assign "$TP" verify-2 F-1
ses "$TP" verify-3 verify "" "$H" F-1=disputed; assign "$TP" verify-3 F-1; frame
is "a fact two verifiers dispute is the author's to narrow, withdraw or make a fork" "$(state_is) $(reason_is)" "AUTHORS_TURN "
fresh; edit "$PLAN/context.md" 's/configurable/configurable at start/'; replan; ses "$TP" execution-2 execution "" "$H2" gaps=1; gapfiles "$TP" execution-2 1
edit "$PLAN/context.md" 's/at start/at its start/'; replan; ses "$TP" execution-3 execution "" "$H2" gaps=1; gapfiles "$TP" execution-3 1; frame
is "two closing rounds that leave it open go to the owner" "$(state_is) $(reason_is)" "NEEDS_OWNER closing"
edit "$PLAN/context.md" 's/at its start/at start now/'; replan; ses "$TP" execution-4 execution "" "$H2" gaps=1; gapfiles "$TP" execution-4 1; frame
is "a third closing round drops the fixed 'of 2' denominator" "$(grep -c 'round 3 (past 2)' <<< "$OUT") $(grep -c '3 closing rounds' <<< "$OUT")" "1 1"
fresh; edit "$PLAN/slices/s1.md" 's/change limit()/change limit() now/'; replan; ses "$TP" execution-2 execution "" "$H2" gaps=0
edit "$PLAN/slices/s1.md" 's/now/again/'; replan; ses "$TP" execution-3 execution "" "$H2" gaps=0
edit "$PLAN/slices/s1.md" 's/again/once more/'; replan; frame
is "unread slices alone after two rounds stay the author's turn and show unread" "$(state_is) $(grep -c '2 slice(s) unread' <<< "$OUT")" "AUTHORS_TURN 1"
fresh; ses "$TP" review-meta-2 review meta "$H" "finding.meta-1= Blocking"; finding "$TP" review-meta-2 meta-1 "spaced"
ses "$TP" reread-meta-1 reread meta "$H" "closed.meta-1= Fixed"; frame
is "recent session counts and convergence gate agree on trimmed/mixed-case values" \
  "$(grep -c 'review-meta-2.*1 blocking, 0 notes' <<< "$OUT") $(grep -c 'reread-meta-1.*1 closed, 0 hold, 0 new' <<< "$OUT") $(grep -c 'review 0' <<< "$OUT")" "1 1 1"
fresh; edit "$PLAN/context.md" 's/configurable/configurable at start/'; replan; ses "$TP" execution-2 execution "" "$H2" gaps=1; gapfiles "$TP" execution-2 1
edit "$PLAN/context.md" 's/at start/at its start/'; replan; ses "$TP" execution-3 execution "" "$H2" gaps=1; gapfiles "$TP" execution-3 1
ses "$TP" verify-2 verify "" "$H2"; rm "$TP/planning/sessions/verify-2/outcome.kv"; live verify-2 running; frame
is "unless a third round is at work" "$(state_is)" RUNNING
fresh; ses "$TP" execution-2 execution "" "$H" gaps=1; gapfiles "$TP" execution-2 1; frame
is "an execution read of the plan the reviews read is no closing round" "$(state_is) $(grep -c 'round [0-9] of 2' <<< "$OUT")" "AUTHORS_TURN 0"

fi; section_end
echo "summary: $PASS passed, $FAIL failed"
section_ended && [ "$FAIL" -eq 0 ]
