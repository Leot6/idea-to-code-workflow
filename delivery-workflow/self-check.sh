#!/usr/bin/env bash
# self-check.sh — delivery's programs against a synthetic product repository
# and topic. It tests what the programs decide (exit codes, gates.tsv and
# ledger rows, the state of git), never how they word it.
set -uo pipefail
export LC_ALL=C
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
ROOT=$(cd "$HERE/.." && pwd)
SECTIONS=(gate take-up conductor-core conductor-checks resume align adopt landing launch supervise crash-slice crash-redo crash-landing crash-review crash-rebase crash-approval crash-cleanup monitor)
WEIGHTS=(1 1 11 10 14 25 4 12 28 3 15 12 15 10 8 12 15 10)
. "$ROOT/tools/section.sh"
section_cli delivery "$@"
GATE="$HERE/gate.sh"
for tool in git perl tmux; do command -v "$tool" > /dev/null || { echo "self-check: $tool is not installed"; exit 2; }; done

T=$(mktemp -d "${TMPDIR:-/tmp}/delivery-check.XXXXXX") || exit 2
T=$(cd "$T" && pwd -P)
cd "$T" || exit 2                     # a session started without a directory of its own writes here, never into a repository
trap 'rm -rf "$T"' EXIT
export GIT_AUTHOR_NAME=check GIT_AUTHOR_EMAIL=check@example.invalid GIT_COMMITTER_NAME=check GIT_COMMITTER_EMAIL=check@example.invalid

hdr_cause() { sed -n 's/^cause: //p' "$1" 2>/dev/null; }   # <plan.amend> -> its cause
kvf() { awk -v k="$2" 'index($0, k "=") == 1 { print substr($0, length(k) + 2); exit }' "$1" 2>/dev/null; }   # <kv file> <key>

# --- a product repository with two commits, and a topic whose run copied topic.kv
REPO="$T/repo"
git init -q "$REPO" && git -C "$REPO" checkout -q -b main
printf 'one\n' > "$REPO/a.txt"; git -C "$REPO" add -A; git -C "$REPO" commit -q -m "first"
printf 'two\n' >> "$REPO/a.txt"; git -C "$REPO" commit -q -am "second"
C1=$(git -C "$REPO" rev-parse HEAD~1); C2=$(git -C "$REPO" rev-parse HEAD)
TP="$T/topic-x"; mkdir -p "$TP/delivery"
topickv() { # <gate lines>...: the run's copy of topic.kv
  { printf 'repo=%s\ntarget=main\nbranch=topic-x\n' "$REPO"; printf '%s\n' "$@"; } > "$TP/delivery/topic.kv"
}
rows() { [ -f "$TP/delivery/gates.tsv" ] && cut -f2,3 "$TP/delivery/gates.tsv" | tr '\t\n' ': '; }   # "<gate>:<rc> " per record
fresh_records() { rm -f "$TP/delivery/gates.tsv"; rm -rf "$TP/delivery/gates" "$TP/delivery/leftovers"; }

SOCK="wfdlv$$"
# The workflow as a run uses it, its sessions played at once by the stand-in
# run.sh; REAL_CONDUCTOR drives the real runner in tmux, for the cases about it
WF="$T/wf"; mkdir -p "$WF"; cp -R "$ROOT/contract" "$ROOT/runner" "$ROOT/delivery-workflow" "$WF/"
mv "$WF/runner/run.sh" "$WF/runner/run.real.sh"; cp "$ROOT/runner/self-check/fake-run.sh" "$WF/runner/run.sh"
CONDUCTOR="$WF/delivery-workflow/conductor.sh"; LAUNCH="$WF/delivery-workflow/launch.sh"; REAL_CONDUCTOR="$HERE/conductor.sh"
trap 'suite_cleanup "$T" "$SOCK"' EXIT
export XDG_CONFIG_HOME="$T/config" XDG_STATE_HOME="$T/state"
RC_DIR="$XDG_CONFIG_HOME/workflows"; mkdir -p "$RC_DIR/backends"
cp "$ROOT/runner/self-check/fake.kv" "$ROOT/runner/self-check/fake.hooks.json" "$RC_DIR/backends/"
printf 'poll=0.3\nheartbeat_fresh=2\nidle_limit=6\ntime_limit=60\ntmux_socket=%s\n' "$SOCK" > "$RC_DIR/runner.kv"
mkdir -p "$T/bin"; echo 0 > "$T/clock"
printf '#!/bin/sh\nif [ "$#" -eq 1 ] && [ "$1" = +%%s ]; then echo $(( $(/bin/date +%%s) + $(cat "%s/clock") )); else exec /bin/date "$@"; fi\n' "$T" > "$T/bin/date"; chmod +x "$T/bin/date"
printf '#!/bin/sh\nexec /bin/sleep 0.2\n' > "$T/bin/sleep"; chmod +x "$T/bin/sleep"

if section gate; then
echo "gate.sh"
topickv 'gate.slice.a=true' 'gate.slice.b=true'
run bash "$GATE" "$TP" slice "$REPO"
is "each run is recorded, in the order declared" "$(rows)" "slice.a:0 slice.b:0 "
is "on HEAD alone: the range is the commit before it to HEAD, and the checkout was clean before and after" \
  "$(cut -f5-9 "$TP/delivery/gates.tsv" | sed -n 1p)" "$C1	$C2	$C2	1	1"
is "its log starts with the command" "$(head -1 "$(cut -f11 "$TP/delivery/gates.tsv" | sed -n 1p)")" "true"
run bash "$GATE" "$TP" slice "$REPO"; expect "run again on the same commit, it is green" 0
is "and runs nothing: each gate is already green there" "$(rows)" "slice.a:0 slice.b:0 "
topickv 'gate.slice.a=true' 'gate.slice.b=true ' ; run bash "$GATE" "$TP" slice "$REPO"
is "a gate whose command changed runs again" "$(rows)" "slice.a:0 slice.b:0 slice.b:0 "

fresh_records; topickv 'gate.slice.a=exit 3' 'gate.slice.b=true'
run bash "$GATE" "$TP" slice "$REPO"; expect "a red gate makes the group red" 1
is "and stops it: the gates after it do not run" "$(rows)" "slice.a:3 "

fresh_records; topickv 'gate.slice.a=true'
printf 'x\n' > "$REPO/stray"; run bash "$GATE" "$TP" slice "$REPO"
expect "green on a checkout with an untracked file proves nothing" 1
rm "$REPO/stray"; run bash "$GATE" "$TP" slice "$REPO"
is "so the gate runs again once the checkout is clean" "$(rows)" "slice.a:0 slice.a:0 "
fresh_records; printf 'stray\n' > "$TP/delivery/leftovers"; printf 'x\n' > "$REPO/stray"
run bash "$GATE" "$TP" slice "$REPO"; expect "an untracked file the leftovers list names does not count" 0
rm "$REPO/stray"
fresh_records; printf 'more\n' >> "$REPO/a.txt"; run bash "$GATE" "$TP" slice "$REPO"
expect "nor does a run with a tracked file changed" 1
git -C "$REPO" checkout -q -- a.txt

fresh_records; topickv 'gate.slice.a=touch made-by-the-gate'
run bash "$GATE" "$TP" slice "$REPO"; expect "nor does a gate that leaves an untracked file behind" 1
rm -f "$REPO/made-by-the-gate"
fresh_records; run bash "$GATE" "$TP" slice "$REPO" --pristine
expect "in a checkout that held only committed content, what a gate leaves is a leftover" 0
is "and is listed as one" "$(cat "$TP/delivery/leftovers")" "made-by-the-gate"
rm -f "$REPO/made-by-the-gate"

fresh_records; topickv 'gate.slice.a=git commit -q --allow-empty -m moved'
run bash "$GATE" "$TP" slice "$REPO"; expect "a gate that moves HEAD proves nothing" 1
git -C "$REPO" reset -q --hard "$C2"; run bash "$GATE" "$TP" slice "$REPO"
expect "nor does its record count for the commit it started on" 1
git -C "$REPO" reset -q --hard "$C2"

fresh_records; export FROM_CALLER=leaked
topickv 'gate.slice.a=echo "range=$GATE_BASE..$GATE_HEAD caller=${FROM_CALLER:-none}"'
run bash "$GATE" "$TP" slice "$REPO"
is "a gate sees its range and nothing of the caller's environment" "$(sed -n 2p "$(cut -f11 "$TP/delivery/gates.tsv")")" "range=$C1..$C2 caller=none"
unset FROM_CALLER
fresh_records; topickv 'gate.final.f=echo "range=$GATE_BASE..$GATE_HEAD"'
git -C "$REPO" commit -q --allow-empty -m third; C3=$(git -C "$REPO" rev-parse HEAD)
run bash "$GATE" "$TP" final "$REPO" "$C1"
is "from that base, however far back, up to HEAD" "$(sed -n 2p "$(cut -f11 "$TP/delivery/gates.tsv")")" "range=$C1..$C3"
fresh_records; topickv 'gate.slice.a=echo "range=$GATE_BASE..$GATE_HEAD"'
run bash "$GATE" "$TP" slice "$REPO"; run bash "$GATE" "$TP" slice "$REPO" "$C1"
is "a single-commit slice record does not satisfy a wider base range" "$(rows)" "slice.a:0 slice.a:0 "
git -C "$REPO" reset -q --hard "$C2"
fresh_records; ln -s "$T" "$T/by-link"; git -C "$REPO" worktree add -q --detach "$REPO-topic-x-check" "$C2"
printf 'repo=%s\ntarget=main\nbranch=topic-x\ngate.final.f=true\n' "$T/by-link/repo" > "$TP/delivery/topic.kv"
run bash "$GATE" "$TP" final "$REPO-topic-x-check" "$C1"; run bash "$GATE" "$TP" final "$REPO-topic-x-check" "$C1"
is "in the temporary checkout it is green, the repository named through a link or not: it does not run again" "$(rows)" "final.f:0 "
git -C "$REPO" worktree remove --force "$REPO-topic-x-check"; rm "$T/by-link"

fi; section_end
if section take-up; then
echo "take_up recovery table"
# Real step, end_ses and take_up from conductor.sh against a 3-line runner recorder.
# open(how role step) | session(state step) | outcome(step status) | run(rc write_status) | want(rc calls end_outcome park) | label
RUN_REC="$T/run-rec.sh"
cat > "$RUN_REC" <<'REC'
#!/usr/bin/env bash
printf '%s ' "$1" >> "$REC_LOG"
[ -z "${REC_WRITE:-}" ] || [ "$1" = stop ] || printf 'step=%s\nstatus=%s\nwaited=0\n' "$REC_STEP" "$REC_WRITE" > "$2/outcome.kv"
exit "${REC_RC:-0}"
REC
chmod +x "$RUN_REC"
TU_N=0
tu_row() {
  local how=$1 role=$2 ostep=$3 sstate=$4 sstep=$5 outstep=$6 outstat=$7 rrc=$8 rwrite=$9
  local wrc=${10} wcalls=${11} wout=${12} wpark=${13} label=${14}
  local tp="$T/tu-$((++TU_N))" d rc calls end_out park_r
  mkdir -p "$tp/plan" "$tp/delivery/sessions/s1-$role-1"
  printf 's1\n' > "$tp/plan/order"
  printf 'repo=%s\ntarget=main\nbranch=tu\nimplementer.backend=fake\nimplementer.model=m\nimplementer.effort=low\nreviewer.backend=fake\nreviewer.model=m\nreviewer.effort=low\n' "$REPO" > "$tp/delivery/topic.kv"
  printf '10\tlaunch\t-\t%s\th\n11\tsession\ts1\t%s\th\trole=%s\tdir=s1-%s-1\thow=%s\tstep=%s\toutcome=running\n' "$C2" "$C2" "$role" "$role" "$how" "$ostep" > "$tp/delivery/ledger.tsv"
  d="$tp/delivery/sessions/s1-$role-1"
  [ "$sstate" = - ] || printf 'state=%s\nstep=%s\n' "$sstate" "$sstep" > "$d/session.kv"
  [ "$outstep" = - ] || printf 'step=%s\nstatus=%s\nwaited=0\n' "$outstep" "$outstat" > "$d/outcome.kv"
  : > "$tp/calls"
  (
    set -uo pipefail
    PROG=conductor; WF_ROOT="$ROOT"; TOPIC="$tp"; D="$tp/delivery"; CO="$REPO"; PLAN=h; RUN="$RUN_REC"; SLICE=""; STEP=""
    . "$HERE/lib.sh"; kv_load "$D/topic.kv"
    eval "$(sed -n '/^step() {$/,/^}$/p; /^end_ses() {/p; /^take_up() {$/,/^}$/p' "$HERE/conductor.sh")"
    REC_LOG="$tp/calls" REC_RC="$rrc" REC_STEP="$ostep" REC_WRITE="${rwrite#-}" take_up
  ) > /dev/null 2>&1; rc=$?
  calls=$(tr ' ' ',' < "$tp/calls" | sed 's/,$//'); [ -n "$calls" ] || calls=none
  end_out=$(awk -F'\t' '$2 == "session" { for (i = 6; i <= NF; i++) if ($i ~ /^outcome=/) o = substr($i, 9) } END { print o }' "$tp/delivery/ledger.tsv")
  park_r=$(kvf "$tp/delivery/park" reason); [ -n "$park_r" ] || park_r=-
  is "$label" "$rc $calls $end_out $park_r" "$wrc $wcalls $wout $wpark"
}
while IFS='|' read -r open ses out run want label; do
  read -r how role ostep <<< "$open"; read -r sstate sstep <<< "$ses"; read -r outstep outstat <<< "$out"
  read -r rrc rwrite <<< "$run"; read -r wrc wcalls wout wpark <<< "$want"; read -r label <<< "$label"
  tu_row "$how" "$role" "$ostep" "$sstate" "$sstep" "$outstep" "$outstat" "$rrc" "$rwrite" "$wrc" "$wcalls" "$wout" "$wpark" "$label"
done <<'TABLE'
start    implementer 1 | starting 1 | - -             | 0 done | 0  wait          done    -                  | starting waits for the step
start    implementer 1 | running  1 | - -             | 0 done | 0  wait          done    -                  | running waits for the step
start    implementer 1 | waiting  1 | - -             | 0 done | 0  wait          done    -                  | waiting waits for the step
start    implementer 1 | held     1 | 1 overloaded    | 0 done | 0  wait          done    -                  | held waits to take up the handed-back step
start    implementer 1 | running  1 | 1 done          | 2 -    | 0  wait          done    -                  | wait refused when open step already ended seals done
start    implementer 1 | running  1 | - -             | 2 -    | 20 wait          running session_unreadable | wait refused without open step outcome leaves step open
start    implementer 1 | idle     1 | 1 done          | 0 -    | 0  none          done    -                  | idle with open step outcome seals done without resending
start    reviewer    1 | idle     1 | 1 done          | 0 -    | 0  stop          done    -                  | idle reviewer with open step outcome seals done and stops session
continue implementer 2 | idle     1 | 1 done          | 0 done | 0  continue      done    -                  | idle with earlier step outcome sends the continue step
start    implementer 1 | ended    1 | 1 done          | 0 -    | 0  none          done    -                  | ended with open step done seals done
start    implementer 1 | ended    1 | 1 failed        | 0 -    | 0  none          failed  -                  | ended with open step failed seals failed
start    implementer 1 | ended    1 | 1 overloaded    | 0 -    | 0  none          failed  -                  | ended after overloaded hand-back becomes failed
start    implementer 1 | ended    1 | 1 operator      | 0 -    | 0  none          failed  -                  | ended after operator hand-back becomes failed
start    implementer 1 | ended    1 | 1 limit_unknown | 0 -    | 0  none          failed  -                  | ended after limit_unknown hand-back becomes failed
start    implementer 1 | ended    1 | - -             | 0 -    | 0  none          failed  -                  | ended at open step with no outcome becomes failed
continue implementer 2 | ended    2 | 1 done          | 0 -    | 0  none          failed  -                  | ended at open continue step with stale outcome becomes failed
continue implementer 2 | ended    1 | 1 done          | 2 -    | 0  continue      refused -                  | continue never sent to an already-ended session returns refused
start    implementer 1 | -        - | - -             | 0 done | 0  start         done    -                  | no session record sends the step under its begin row
TABLE
fi; section_end
# an implementer that makes the slice's one commit and runs the gates it is told to; a reviewer that finds it conforms
# (it finds gate.sh beside the runner, and the topic above its own session
# directory; it runs the gates on its first turn only, so the conductor checks
# what a later turn commits)
cat > "$T/implementer" <<'EOF'
turn() { printf 'line %s\n' "$1" >> a.txt; git commit -q -am "add line $1"; [ "$1" != 1 ] || bash "$RUNNER/../delivery-workflow/gate.sh" "$DIR/../../.." slice "$PWD" > /dev/null
         printf 'a later slice may rely on three lines\n' > "$DIR/notes.md"; result status=done; end_turn; }
EOF
cat > "$T/reviewer" <<'EOF'
turn() { printf 'conforms\n' > "$DIR/review.md"; result status=done verdict=conforms; end_turn; }
EOF
# a topic: a plan of one slice the owner signed, its run's topic.kv, and its checkout on the topic branch
topic() { # <name> [<slice id>]: a fresh product repository and topic; sets TP, CO
  set -e  # a broken fixture must stop this section, never pass with missing setup
  local r="$T/$1-repo" sid=${2:-s1}
  git init -q "$r" && git -C "$r" checkout -q -b main
  printf 'one\n' > "$r/a.txt"; git -C "$r" add -A; git -C "$r" commit -q -m "first"
  printf 'two\n' >> "$r/a.txt"; git -C "$r" commit -q -am "second"
  TP="$T/$1"; CO="$r-$1"; mkdir -p "$TP/plan/slices" "$TP/delivery"
  printf '## Core need\n\ncount\n' > "$TP/plan/context.md"; printf '# Invariants\n\nnone\n' > "$TP/plan/invariants.md"
  printf 'commit: 1 count to three\n\n## What\n\nadd a line\n\n## Why\n\nthe need\n\n## Self-check\n\ncase three: red without the line\n' > "$TP/plan/slices/$sid.md"
  printf '%s\n' "$sid" > "$TP/plan/order"
  printf 'repo=%s\ntarget=main\nbranch=%s\ngate.slice.lines=test "$(wc -l < a.txt)" -ge 2\ngate.final.lines=test "$(wc -l < a.txt)" -ge 3\n' "$r" "$1" > "$TP/topic.kv"
  printf 'implementer.backend=fake\nimplementer.model=%s\nimplementer.effort=low\nreviewer.backend=fake\nreviewer.model=%s\nreviewer.effort=low\n' "$T/implementer" "$T/reviewer" >> "$TP/topic.kv"
  cp "$TP/topic.kv" "$TP/delivery/topic.kv"
  printf 'path=%s\ncommit=in-place\n' "$ROOT" > "$TP/delivery/workflow"
  [ -n "${NO_CHECKOUT:-}" ] || git -C "$r" worktree add -q -b "$1" "$CO" main
  set +e
}
signed() { printf 'hash: %s\ntime: 1\nsigned: d1\n' "$(bash "$ROOT/contract/plan_check.sh" hash "$TP")" > "$TP/plan.converged"; }
own_pin() { # <name>: as after an amendment: the topic branch has a commit, the pin tip there, and on it an anchor (a2) of a region only the branch has
  set -e
  printf 'own\n' > "$CO/own.txt"; git -C "$CO" add own.txt; git -C "$CO" commit -q -m "the topic's own"; git -C "$T/$1-repo" worktree add -q --detach "$T/$1-tip" "$1"
  printf 'base: %s\n' "$(git -C "$T/$1-repo" rev-parse main)" > "$TP/plan.amend"
  bash "$ROOT/contract/anchor.sh" pin "$TP" tip "$T/$1-tip" > /dev/null; bash "$ROOT/contract/anchor.sh" add "$TP" tip own.txt 1 1 own > /dev/null; rm "$TP/plan.amend"
  set +e
}
two_commits() { awk '{ print } $0 == "commit: 1 count to three" { print "commit: 1 and four" }' "$TP/plan/slices/s1.md" > "$T/s1.md" && mv "$T/s1.md" "$TP/plan/slices/s1.md"; }
until_status() { # <state> <seconds>: wait until launch.sh status reads that state
  local i; for ((i = 0; i < $2 * 5; i++)); do case $(bash "$LAUNCH" status "$TP" 2>/dev/null | head -1) in "state=$1"|"state=$1 "*) return 0 ;; esac; sleep 0.2; done; return 1
}
kinds() { cut -f2 "$TP/delivery/ledger.tsv" | tr '\n' ' '; }   # the ledger's rows, by kind
reviews() { awk -F'\t' '$2 == "review"' "$TP/delivery/ledger.tsv" | tr '\t' '\n' | sed -n 's/^verdict=//p' | tr '\n' ' '; }   # each review's verdict
finals() { awk -F'\t' '$2 == "final_gate"' "$TP/delivery/ledger.tsv" | tr '\t' '\n' | sed -n 's/^result=//p' | tr '\n' ' '; }   # each final gate's result
implementer() { # <scenario body>: this topic's implementer
  printf '%s\n' "$1" > "$TP.implementer"
  subst "s#^implementer.model=.*#implementer.model=$TP.implementer#" "$TP/topic.kv" "$TP/delivery/topic.kv"
}
setkv() { printf '%s\n' "$1" >> "$TP/topic.kv"; printf '%s\n' "$1" >> "$TP/delivery/topic.kv"; }   # <key=value>
subst() { local prog=$1 f; shift; for f in "$@"; do sed "$prog" "$f" > "$f.tmp" && mv "$f.tmp" "$f"; done; }   # <sed program> <file>...: in place, in any sed
answered() { subst 's/^resolved=0$/resolved=1/' "$TP/delivery/park"; }   # what launch.sh does once a park is answered
session_dirs() { local d n=0; for d in "$TP"/delivery/sessions/"$1-$2"-*; do [ ! -d "$d" ] || n=$((n + 1)); done; echo "$n"; }   # <slice> <role>: how many sessions of that kind stand
green_on() { awk -F'\t' -v c="$1" '$2 == "slice.lines" && $3 == 0 && $6 == c' "$TP/delivery/gates.tsv" | grep -c .; }   # <commit>
reviewer() { # <scenario body>: this topic's reviewer
  printf '%s\n' "$1" > "$TP.reviewer"
  subst "s#^reviewer.model=.*#reviewer.model=$TP.reviewer#" "$TP/topic.kv" "$TP/delivery/topic.kv"
}
finding() { printf 'mkdir -p "$DIR/findings"; printf "class: %s\\ntitle: t\\n\\nbody\\n" > "$DIR/findings/%s.md";' "$2" "$1"; }   # <n> <class>: a scenario line writing that finding's file
twice() { # <first turn> <second turn>: an implementer that is told once
  implementer "turn() { if [ \"\$1\" = 1 ]; then $1; else $2; fi; result status=done; end_turn; }"
}
kill_during() { # <the input of a step> [dies]: kills the conductor once that step's turn has begun; with dies, its session too
  local d=${1%/*} n=${1##*/input.}; n=${n%.md}
  ( set -m; bash "$CONDUCTOR" "$TP" > /dev/null 2>&1 & echo $! > "$T/c.pid"; wait ) &
  for i in $(seq 1 100); do [ -e "$d/entered.$n" ] && break; sleep 0.1; done
  [ -e "$d/entered.$n" ] && [ "$(kvf "$d/outcome.kv" step)" != "$n" ] || no "step $n of $(basename "$d") was running when the conductor was killed"
  if [ -n "${2:-}" ]; then kill -- -"$(cat "$T/c.pid")" 2>/dev/null; else kill "$(cat "$T/c.pid")" 2>/dev/null; fi; wait
}
rule_ok() { local n; n=$(ls "$TP/delivery/rulings" 2> /dev/null | grep -c .); mkdir -p "$TP/delivery/rulings"; printf 'park: %s\nscope: slice\n%s\nso be it\n' "$(kvf "$TP/delivery/park" id)" "${1:+accept: yes$'\n'}" > "$TP/delivery/rulings/land.$((n + 1)).md"; answered; }   # [accept]: the owner's ruling on the park

# --- A conductor stopped at any ledger row. stops <label> <name> <first> <points> <setup> <step>...: topic <name>, made by
# <setup>, goes through its steps (C: a conductor run; else the owner's act) whole, with a workflow whose ledger() keeps
# the topic before and after each append; then from each copy at or after the first row <first> (an awk condition) holds
# of, the conductor starts again and the later steps follow. <points>: the named points (below) the copies are kept at.
# Sessions act on what the checkout shows, as sessions started again would.
stops() {
  local label=$1 name=$2 first=$3 points=$4 k="$T/keep.$2" i j n p rc rcs="" m=0 bad="" named=""; local -a steps; shift 4
  grep -q '^keep()' "$WF/delivery-workflow/lib.sh" || cat >> "$WF/delivery-workflow/lib.sh" <<'EOF'
eval "orig_$(declare -f ledger)"; ledger() { local r; keep before; orig_ledger "$@"; r=$?; keep after; [ "${DIE_AFTER:-}" != "$1 ${3:-}" ] || exit 99; return $r; }
keep() { [ -n "${KEEP:-}" ] || return 0; local n=$(( $({ wc -l < "$TOPIC/delivery/ledger.tsv"; } 2> /dev/null || echo 0) )); [ "$1" = after ] || n=$((n + 1)); mkdir -p "$KEEP/$n.$1" && cp -a "$KEEP_OF" "$KEEP_OF"[.-]* "$KEEP/$n.$1/" || exit 97; }
EOF
  # points between actions one row stands for, until each has a row of its own: a rebase that met a conflict, notes
  # about to be published, a checkout and a branch cleaned away, a redo's branch kept and set back
  grep -q 'keep notes' "$CONDUCTOR" || { perl -0777 -ne 'exit 1 unless s/(rebase_end; return 0; \}\n)(    git -C "\$CO" rebase --abort\n)/$1    keep rebase_conflict\n$2/ && s/(\[ ! -s "\$IMPL\/notes.md" \])/keep notes; $1/
      && s/(kept\+="\$CO "\n)/$1  keep unchecked\n/ && s/(kept\+="\$\{KV\[branch\]\} "\n)/$1  keep unbranched\n/
      && s/(update-ref "\$ref" "\$head" && )/${1}keep redo_kept && / && s/(is not where the slice before it ended"\n)/$1  keep redo_reset\n/; print' "$CONDUCTOR" > "$CONDUCTOR.keep" \
      && mv "$CONDUCTOR.keep" "$CONDUCTOR" || { echo "self-check: the conductor moved, so a named point has no place"; exit 2; }; }
  eval "$1"; shift; steps=("$@"); rm -rf "${k:?}"; mkdir -p "$k"
  for i in "${!steps[@]}"; do
    n=$({ wc -l < "$TP/delivery/ledger.tsv"; } 2> /dev/null || echo 0)
    if [ "${steps[$i]}" = C ]; then KEEP="$k/$i" KEEP_OF="$T/$name" bash "$CONDUCTOR" "$TP" > /dev/null 2>&1; rc=$?; rcs+="rc $i $rc"$'\n'
      for ((j = n + 1, n = $(wc -l < "$TP/delivery/ledger.tsv"); j <= n; j++)); do [ -d "$k/$i/$j.before" ] && [ -d "$k/$i/$j.after" ] || bad+=" $j"; done
    else eval "${steps[$i]}"; fi
  done
  { decided; printf '%s' "$rcs"; } > "$k/want"; cp "$TP/delivery/ledger.tsv" "$k/ledger.tsv"
  is "$label: the whole run ends where it should, each conductor with the exit it should, kept before and after each row" \
    "$(tail -1 "$k/ledger.tsv" | cut -f2)$(awk 'NF { printf " %s", $3 }' <<< "$rcs")${bad:+, none kept at$bad}" "${END:-await_approval}${RCS:-$(for i in "${steps[@]}"; do [ "$i" != C ] || printf ' 0'; done)}"
  first=$(awk -F'\t' "$first { print NR; exit }" "$k/ledger.tsv")
  for p in $(cd "$k" && ls -d [0-9]*/[0-9]*.* | awk -F'[/.]' '{ print $2 * 10 + ($3 == "after" ? 9 : $3 == "before" ? 5 : 1), $0 }' | sort -k1,1n -k2,2 | cut -d' ' -f2); do
    i=${p%%/*}; n=${p#*/}; [ "${n%%.*}" -ge "$first" ] || continue
    case $n in *.before|*.after) m=$((m + 1)) ;; *) named+=" $n" ;; esac; from "$name" "$n"; decided > "$k/kept"; rcs=$(awk -v i="$i" '$1 == "rc" && $2 < i' "$k/want")$'\n'
    bash "$CONDUCTOR" "$TP" > /dev/null 2>&1; rcs+="rc $i $?"$'\n'      # every run's exit, the earlier steps' as the whole run ended them
    for ((j = i + 1; j < ${#steps[@]}; j++)); do if [ "${steps[$j]}" = C ]; then bash "$CONDUCTOR" "$TP" > /dev/null 2>&1; rcs+="rc $j $?"$'\n'; else eval "${steps[$j]}"; fi; done
    { decided; printf '%s' "$rcs" | sed '/^$/d'; } > "$k/got"; cmp -s "$k/want" "$k/got" || printf '%s\t%s\n' "$(sig "$k/want" "$k/got" "$k/kept")" "$n"
  done > "$k/off"
  is "$label" "$(awk -F'\t' '!($1 in at) { o[++m] = $1 } { at[$1] = at[$1] " " $2 } END { for (i = 1; i <= m; i++) print o[i] ":" at[o[i]] }' "$k/off"
    [ -z "$named" ] || echo "named:$named"; echo "$m replayed")" "$([ -z "$points" ] || echo "named: $points"; echo "$((2 * ($(wc -l < "$k/ledger.tsv") - first + 1))) replayed")"
}
from() { rm -rf "${T:?}/${1:?}" "${T:?}/${1:?}"[.-]*; cp -a "$T/keep.$1"/*/"$2"/. "$T/"; TP="$T/$1"; CO="$T/$1-repo-$1"; }   # <name> <copy>: topic <name> as stops kept it at that copy
decided() { # what a run decided, as another run can repeat it: its rows but launches and waits, without clocks; what each session was sent; the refs; the notes
  local f; local -a in=("$TP"/delivery/sessions/*/input.*.md); [ -e "${in[0]}" ] || in=()
  { awk -F'\t' '$2 != "launch" && !($2 == "session" && /\thow=wait(\t|$)/) { o = $2 " " $3 " " $4 " " $5; for (i = 6; i <= NF; i++) if ($i ~ /^[a-z_.]+=/ && $i !~ /^waited=/) o = o " " $i; print o }' "$TP/delivery/ledger.tsv" 2> /dev/null
    norm input "$TP/delivery/sessions/" "${in[@]}"
    git -C "$TP-repo" for-each-ref --format='ref %(refname) %(objectname)'; norm notes "$TP/delivery/notes.md" "$TP/delivery/notes.md"
    sed 's/^/anchors /' "$TP/delivery/land-anchors" 2> /dev/null; sed -n 's/.*kept at \([^:]*\):.*/\1/p' "$TP/delivery/notes.md" 2> /dev/null | while read -r f; do echo "kept $(git -C "$TP-repo" rev-parse -q --verify "$f^{tree}")"; done; } | norm
}
# norm [<label> <prefix> <file>...]: its input's whole lines, each commit or tree named by its tree and each clock
# reading by #; with files, "<label> <file less prefix> <the blob hash of its lines so written>" for each. One git
# names every tree, one more hashes every file.
norm() { perl -e '
  use strict; use File::Temp qw(tempfile); my ($repo, $label, $pre, @files) = @ARGV; my (%tree, @texts);
  sub git { my ($in, @arg) = @_; my ($fh, $fn) = tempfile(UNLINK => 1); print $fh $in; close $fh; open(my $save, "<&", \*STDIN);
    open(STDIN, "<", $fn); open(my $g, "-|", "git", @arg) or die; my @o = <$g>; close $g; open(STDIN, "<&", $save); chomp @o; @o }
  sub trees { my %new; for (@_) { $new{$1} = 1 while /(?<![0-9a-f])([0-9a-f]{40})(?![0-9a-f])/g } my @q = grep { !exists $tree{$_} } sort keys %new;
    return unless @q; my @o = git(join("", map { "$_^{tree}\n" } @q), "-C", $repo, "cat-file", "--batch-check=%(objectname)");
    @tree{@q} = map { /^([0-9a-f]{12})[0-9a-f]{28}$/ ? $1 : "" } @o }
  sub line { my $l = shift; while ($l =~ /(?<![0-9a-f])([0-9a-f]{40})(?![0-9a-f])/) { my $s = $1; trees($s); $l =~ s/\Q$s\E/T:$tree{$s}/g }
    $l =~ s/[0-9]{10}(?:\.[0-9]+)?/#/g; "$l\n" }
  { local $/; if (!defined $label) { push @texts, <STDIN> // "" } for (@files) { my $t = ""; if (open(my $h, "<", $_)) { $t = <$h> // "" } push @texts, $t } }
  trees(@texts); @texts = map { join "", map { line($_) } /([^\n]*)\n/g } @texts;
  if (!defined $label) { print @texts; exit }
  my @fn = map { my ($fh, $fn) = tempfile(UNLINK => 1); print $fh $_; close $fh; $fn } @texts;
  my @h = @fn ? git("", "hash-object", "--no-filters", "--", @fn) : ();
  for my $i (0 .. $#files) { my $rel = substr($files[$i], length $pre); print join(" ", grep { length } $label, $rel, substr($h[$i], 0, 12)), "\n" }
' "$TP-repo" "$@"; }
sig() { # <want> <got> <kept> -> how got ends otherwise: park=<reason> when its last run parked where the whole run did not and, from the kept copy, did nothing else; a word for each line one has and the other not, +<first word> for got's, -<first word> for the other's, xN for N alike; rc=<n> when its last run ended otherwise
  local base=$1 head="" a b
  a=$(grep '^rc ' "$1" | tail -1 | cut -d' ' -f3); b=$(grep '^rc ' "$2" | tail -1 | cut -d' ' -f3)
  if [ "$b" = 20 ] && [ "$a" != 20 ]; then base=$3; head=park=$(grep '^park ' "$2" | tail -1 | sed -n 's/.* reason=\([^ ]*\).*/\1/p'); fi
  { diff <(grep -v '^rc ' "$base") <(grep -v '^rc ' "$2"); diff <(grep '^rc ' "$1" | sed '$d') <(grep '^rc ' "$2" | sed '$d'); } \
    | awk -v h="$head" -v rc="$([ -n "$head" ] || [ "$a" = "$b" ] || echo "rc=$b")" '
      /^[<>] / { t = (substr($0, 1, 1) == ">" ? "+" : "-") $2; if (h != "" && t == "+park" && !d) { d = 1; next } n[t]++ }
      END { for (t in n) print t (n[t] > 1 ? "x" n[t] : ""); if (h != "") print h; if (rc != "") print rc }' | sort | paste -sd' ' -
}
# acting <the target's change meanwhile>: builds once and adds each fix given once; landing, rebases keeping both sides and
# amends. judging <slice> <landing>: conforms; always (blocking); or fixes: blocking, then rule, until a.txt has each fix
acting() {
  implementer "$(cat <<'EOF'
turn() { f=$(grep -o '/[^ `]*/findings/[^ `]*\.md' "${2#Read and execute }" 2> /dev/null | sed -n 1p); c=$(sed -n 's/^class: //p' "$f" 2> /dev/null)
  if [ -n "$f" ]; then grep -qx "fixed $c" a.txt || { echo "fixed $c" >> a.txt; git add a.txt; case $DIR in */land-*) git commit -q --amend --no-edit ;; *) git commit -q -m "fix $c" ;; esac; }
  elif [[ $DIR == */land-* ]]; then git rebase -q main > /dev/null 2>&1 || { printf 'one\nTWO\nbuilt\n' > a.txt; git add a.txt; GIT_EDITOR=true git rebase --continue > /dev/null 2>&1; }
  else grep -qx built a.txt || { echo built >> a.txt; git commit -q -am build; echo "built a.txt" > "$DIR/notes.md"; ( cd "${DIR%/delivery/*}-repo" && meanwhile ); }; fi; result status=done; end_turn; }
EOF
)
meanwhile() { $1; }"
}
judging() {
  reviewer "$(cat <<'EOF'
judge() { mkdir -p "$DIR/findings"; case $1:$(grep -cx 'fixed blocking' a.txt):$(grep -cx 'fixed rule' a.txt) in
  always:*|fixes:0:*) printf 'class: blocking\ntitle: t\n\nbody\n' > "$DIR/findings/1.md"; result status=done verdict=findings finding.1=blocking ;;
  fixes:1:0) printf 'class: rule\ntitle: t\n\nbody\n' > "$DIR/findings/2.md"; result status=done verdict=conforms finding.2=rule ;;
  *) result status=done verdict=conforms ;; esac; }
EOF
)
turn() { case \$DIR in */land-*) judge $2 ;; *) judge $1 ;; esac; end_turn; }"
}
against='printf "one\nTWO\n" > a.txt && git commit -q -am against'

if section conductor-core; then
echo "the conductor"
# three cases drive the real runner in tmux: this slice, a step handed back, a conflicted landing
topic t1; BASE1=$(git -C "$CO" rev-parse HEAD)
run bash "$REAL_CONDUCTOR" "$TP"; expect "a slice done and reviewed, the topic waits for the owner's approval" 0
is "each step is in the ledger, in order" "$(kinds)" "launch start_check session session session session review commit slice_done final_gate await_approval "
is "the slice's commit is on the topic branch" "$(git -C "$CO" rev-list --count "$BASE1..t1")" "1"
is "and the target is untouched" "$(git -C "$CO" rev-parse main)" "$BASE1"
is "every slice gate is green on it, and the final gate on the topic" \
  "$(awk -F'\t' '$3 == 0 { print $2 }' "$TP/delivery/gates.tsv" | sort -u | tr '\n' ' ')" "final.lines slice.lines "
told_turn_end "$TP/delivery/sessions/s1-implementer-1/input.1.md" && ok "a no-count backend gets the runner's constraint in delivery" || no "a no-count backend gets the runner's constraint in delivery"
is "what the implementer left for later slices is kept" "$(grep -c 'three lines' "$TP/delivery/notes.md")" "1"
is "and its session is ended" "$(tmux -L "$SOCK" ls 2>/dev/null | grep -c 's1-implementer')" "0"

topic t2; BASE2=$(git -C "$CO" rev-parse HEAD)
reviewer "turn() { if [ \"\$(basename \"\$DIR\")\" = s1-reviewer-1 ]; then $(finding 1 blocking) result status=done verdict=findings finding.1=blocking; else result status=done verdict=conforms; fi; end_turn; }"
run bash "$CONDUCTOR" "$TP"; expect "a blocking finding goes back to the implementer, and a second review that finds it fixed completes the slice" 0
is "two reviews" "$(reviews)" "findings conforms "
is "each reviewer's session ended once its verdict was recorded" "$(cat "$TP"/delivery/sessions/s1-reviewer-*/session.kv | sed -n 's/^state=//p' | sort -u)" "ended"
is "with the fix a commit of its own" "$(git -C "$CO" rev-list --count "$BASE2..t2")" "2"
is "checked like any other: the slice gates are green on it too" "$(green_on "$(git -C "$CO" rev-parse t2)")" "1"
topic t3
reviewer "turn() { $(finding 1 blocking) result status=done verdict=findings finding.1=blocking; end_turn; }"
run bash "$CONDUCTOR" "$TP"; expect "a second review that still finds it blocking stops for the owner" 20
is "as a park for that reason, after two reviews" "$(kvf "$TP/delivery/park" reason) $(reviews)" "review_findings findings findings "
answer() { mkdir -p "$TP/delivery/rulings"; { printf 'park: %s\nscope: slice\n' "$(kvf "$TP/delivery/park" id)"; [ -z "${2:-}" ] || printf 'accept: yes\n'; printf '\n%s\n' "$1"; } > "$TP/delivery/rulings/s1.$RANDOM.md"; answered; }   # <words> [accept]: the owner's ruling on the park
blocks_twice="turn() { case \$(basename \"\$DIR\") in s1-reviewer-3) result status=done verdict=conforms ;; *) $(finding 1 blocking) result status=done verdict=findings finding.1=blocking ;; esac; end_turn; }"
topic t60; reviewer "$blocks_twice"; run bash "$CONDUCTOR" "$TP"; answer "the caller bounds it" accept
run bash "$CONDUCTOR" "$TP"; expect "what a second review still finds, accepted by the owner" 0
is "leaves the slice done as it is, reviewed no more" "$(reviews)$(kinds | tr ' ' '\n' | grep -c '^accepted$') $(kinds | tr ' ' '\n' | grep -c '^slice_done$')" "findings findings 1 1"
run bash "$HERE/launch.sh" status "$TP" --land; is "and the owner reads it again before he approves the landing" "$(grep -c 'accepted by s1\.' <<< "$OUT")" 1
topic t113; reviewer "$blocks_twice"; run bash "$CONDUCTOR" "$TP"; bash "$LAUNCH" rule "$TP" --text "bound it at five" > /dev/null
bash "$LAUNCH" rule "$TP" --accept --text "the caller bounds it" > /dev/null; answered; run bash "$CONDUCTOR" "$TP"
is "a second ruling on the same park, given before the launch, replaces the first: what the review found is accepted, and no fix is sent for it" \
  "$RC $(kinds | tr ' ' '\n' | grep -c '^accepted$') $(grep -c $'\tinput=fix\t' "$TP/delivery/ledger.tsv") $(ls "$TP/delivery/rulings" | tr '\n' ' ')" "0 1 1 s1.2.md "
topic t104; reviewer "turn() { $(finding 1 blocking) result status=done verdict=findings finding.1=blocking; end_turn; }"; run bash "$CONDUCTOR" "$TP"; answer "the caller bounds it" accept
run bash "$CONDUCTOR" "$TP"; bash "$LAUNCH" redo "$TP" --from s1 --text again > /dev/null; run bash "$CONDUCTOR" "$TP"
is "a slice done again asks the owner again what his earlier ruling answered" "$RC $(kvf "$TP/delivery/park" reason) $(kinds | tr ' ' '\n' | grep -c '^park$')" "20 review_findings 2"
answer "the caller bounds it" accept; run bash "$CONDUCTOR" "$TP"
is "what he accepts in a slice done again is recorded too" "$RC $(kinds | tr ' ' '\n' | grep -c '^accepted$')" "0 2"
topic t61; reviewer "$blocks_twice"; run bash "$CONDUCTOR" "$TP"; answer "bound it at five"
run bash "$CONDUCTOR" "$TP"; expect "a ruling that says what to change" 0
is "goes to the implementer, and a fresh review judges again" "$(reviews)$(grep -c 'rulings/s1\.' "$TP/delivery/sessions/s1-implementer-1/input.3.md")" "findings findings conforms 1"
blocks_all="turn() { $(finding 1 blocking) result status=done verdict=findings finding.1=blocking; end_turn; }"
topic t63; signed; reviewer "$blocks_all"; run bash "$CONDUCTOR" "$TP"; bash "$LAUNCH" rule "$TP" --text "bound it at five" > /dev/null; answered
run bash "$CONDUCTOR" "$TP"
is "a third review that still blocks parks at review.3" "$RC $(kvf "$TP/delivery/park" reason) $(kvf "$TP/delivery/park" step) $(reviews)" "20 review_findings review.3 findings findings findings "
run bash "$LAUNCH" rule "$TP" --text "try one more fix"; rc_r3=$RC
mkdir -p "$TP/delivery/rulings"; printf 'park: %s\nscope: slice\n\nhand-written fix\n' "$(kvf "$TP/delivery/park" id)" > "$TP/delivery/rulings/s1.99.md"
run bash "$LAUNCH" launch "$TP" --in-place; rc_l3=$RC
answered; run bash "$CONDUCTOR" "$TP"; rc_c3=$RC
is "after review 3, plain rule is refused and a non-accept ruling cannot start a fourth review" \
  "$rc_r3 $rc_l3 $rc_c3 $(kvf "$TP/delivery/park" reason) $(kvf "$TP/delivery/park" step) $(reviews)$(grep -c 'after=s1-reviewer-3' "$TP/delivery/ledger.tsv")" \
  "1 1 20 review_findings review.3 findings findings findings 0"
run bash "$LAUNCH" rule "$TP" --accept --text "accept after three"; rc_a3=$RC; answered; run bash "$CONDUCTOR" "$TP"
is "while rule --accept still completes the slice with no fourth review" \
  "$rc_a3 $RC $(reviews)$(kinds | tr ' ' '\n' | grep -c '^accepted$') $(kinds | tr ' ' '\n' | grep -c '^slice_done$')" \
  "0 0 findings findings findings 1 1"
topic t63b; signed; reviewer "$blocks_all"; run bash "$CONDUCTOR" "$TP"; bash "$LAUNCH" rule "$TP" --text "try once" > /dev/null; answered
run bash "$CONDUCTOR" "$TP"; run bash "$LAUNCH" amend "$TP" --text "change the plan instead"; rc_am3=$RC
answered; run bash "$CONDUCTOR" "$TP"
is "after review 3, amend still hands the plan back" "$rc_am3 $RC $(kvf "$TP/delivery/park" reason) $(hdr_cause "$TP/plan.amend")" "0 20 plan_amend owner"
printf 'amended\n' >> "$TP/plan/slices/s1.md"; rm "$TP/plan.amend"; signed; answered; reviewer "$(cat "$T/reviewer")"; run bash "$CONDUCTOR" "$TP"
is "and once amended, the slice gets a fresh review from round 1" "$RC $(awk -F'\t' '$2 == "unpark" && /reason=plan_amend/ { u = 1 } u && $2 == "review" { print $6, $7; exit }' "$TP/delivery/ledger.tsv")" "0 round=1 verdict=conforms"
topic t115; reviewer "$blocks_twice"; implementer 'turn() { [ "$(basename "$DIR"):$1" != s1-implementer-1:3 ] || return 0; printf "x\n" >> a.txt; git commit -q -am "add line $1"; result status=done; end_turn; }'
run bash "$CONDUCTOR" "$TP"; answer "bound it at five"; run bash "$CONDUCTOR" "$TP"; park_then=$(kvf "$TP/delivery/park" reason); answered; run bash "$CONDUCTOR" "$TP"
is "a ruled fix its session failed is made by a fresh one, and the park that came between does not have the owner asked again" \
  "$park_then $RC $(reviews)$(awk -F'\t' '$2 == "park" && /\treason=review_findings\t/' "$TP/delivery/ledger.tsv" | grep -c .)" "sessions_failed 0 findings findings conforms 1"
is "the fresh fallback rewrites old-session output paths in the replayed ruled fix while keeping the original sidecar" \
  "$(grep -cE 's1-implementer-1/(notes|question|amend)\.md' "$TP/delivery/sessions/s1-implementer-2/input.1.md") $(grep -c 's1-implementer-2/notes\.md' "$TP/delivery/sessions/s1-implementer-2/input.1.md") $(grep -c 's1-implementer-2/question\.md' "$TP/delivery/sessions/s1-implementer-2/input.1.md") $(grep -c 's1-implementer-2/amend\.md' "$TP/delivery/sessions/s1-implementer-2/input.1.md") $(grep -c 's1-implementer-1/notes\.md' "$TP/delivery/sessions/s1-implementer-1.fix.s1-reviewer-2")" \
  "0 2 2 2 1"
topic t115b
reviewer "turn() { if [ \"\$(basename \"\$DIR\")\" = s1-reviewer-1 ]; then $(finding 1 blocking) result status=done verdict=findings finding.1=blocking; else result status=done verdict=conforms; fi; end_turn; }"
implementer 'turn() { [ "$(basename "$DIR"):$1" != s1-implementer-1:2 ] || return 0; printf "x\n" >> a.txt; git commit -q -am "add line $1"; printf "%s\n" "$(basename "$DIR") note" >> "$DIR/notes.md"; result status=done; end_turn; }'
run bash "$CONDUCTOR" "$TP"; answered; run bash "$CONDUCTOR" "$TP"
is "fresh fallback carries prior session notes into the replacement and publishes them once" \
  "$RC $(grep -c '^s1-implementer-1 note$' "$TP/delivery/sessions/s1-implementer-2/notes.md") $(grep -c '^s1-implementer-1 note$' "$TP/delivery/notes.md") $(grep -c '^s1-implementer-2 note$' "$TP/delivery/notes.md")" \
  "0 1 1 1"
topic t62; reviewer "$blocks_twice"
implementer 'turn() { if [ "$1" -le 2 ]; then printf "x\n" >> a.txt; git commit -q -am "add line $1"; result status=done; else printf "retries move to the caller\n" > "$DIR/amend.md"; result status=plan_amend; fi; end_turn; }'
run bash "$CONDUCTOR" "$TP"; answer "retries belong to the caller"
run bash "$CONDUCTOR" "$TP"; expect "a ruling that redesigns" 20
is "hands the plan back through the implementer" "$(kvf "$TP/delivery/park" reason) $(hdr_cause "$TP/plan.amend")" "plan_amend implementer"
topic t4; BASE4=$(git -C "$CO" rev-parse HEAD)
reviewer "turn() { $(finding 1 rule) result status=done verdict=conforms finding.1=rule; end_turn; }"
run bash "$CONDUCTOR" "$TP"; expect "a rule finding with nothing blocking is repaired" 0
is "once, and not reviewed again" "$(reviews)$(git -C "$CO" rev-list --count "$BASE4..t4")" "conforms 2"
topic t5
reviewer "turn() { if [ \"\$(basename \"\$DIR\")\" = s1-reviewer-1 ]; then $(finding 1 note) result status=done verdict=conforms finding.1=rule; else result status=done verdict=conforms; fi; end_turn; }"
run bash "$CONDUCTOR" "$TP"; expect "a finding whose line and file disagree" 0
is "counts as blocking: it is fixed and reviewed again" "$(reviews)" "findings conforms "
topic t6; BASE6=$(git -C "$CO" rev-parse HEAD)
reviewer "turn() { $(finding 1 note) result status=done verdict=conforms finding.1=note; end_turn; }"
run bash "$CONDUCTOR" "$TP"; expect "a note with nothing blocking starts no unreviewed fix" 0
is "no extra commit, and the note stays in the landing report" \
  "$(reviews)$(git -C "$CO" rev-list --count "$BASE6..t6") $(bash "$LAUNCH" status "$TP" --land 2>/dev/null | grep -c 'findings/1[.]md')" "conforms 1 1"
topic t121
reviewer "turn() { if [ \"\$(basename \"\$DIR\")\" = s1-reviewer-1 ]; then $(finding 1 blocking) $(finding 2 note) result status=done verdict=findings finding.1=blocking finding.2=note; else result status=done verdict=conforms; fi; end_turn; }"
run bash "$CONDUCTOR" "$TP"
is "a note beside a blocking finding is not sent to fix" "$(reviews)$(grep -o 'findings/[12][.]md' "$TP/delivery/sessions/s1-implementer-1.fix.s1-reviewer-1" | sort -u | tr '\n' ' ')" "findings conforms findings/1.md "
topic t7; reviewer "turn() { printf 'edited\\n' >> a.txt; result status=done verdict=conforms; end_turn; }"
run bash "$CONDUCTOR" "$TP"; expect "a reviewer that changes the checkout" 20
is "stops the topic" "$(kvf "$TP/delivery/park" reason)" "reviewer_changed_code"
bad_review() { # <topic> <reviewer scenario>: a broken instrument is not a conforming review
  local r d a
  topic "$1"; reviewer "$2"; run bash "$CONDUCTOR" "$TP"
  read -r r d a < <(awk -F'\t' '$2 == "review" { r++ } $2 == "slice_done" { d++ } $2 == "await_approval" { a++ } END { print r+0, d+0, a+0 }' "$TP/delivery/ledger.tsv")
  is "$1: malformed reviewer result parks without a verdict or completion" "$RC $(kvf "$TP/delivery/park" reason) $r $d $a" "20 session_unreadable 0 0 0"
}
bad_review bad-blocked 'turn() { result status=blocked; end_turn; }'
bad_review bad-missing 'turn() { result status=done; end_turn; }'
bad_review bad-unknown 'turn() { result status=done verdict=unexpected; end_turn; }'
bad_review bad-findings 'turn() { result status=done verdict=findings; end_turn; }'

fi; section_end
if section conductor-checks; then
echo "the conductor, checks"
# each rule a commit message keeps: the implementer breaks it, is told, and amends
fixer() { # <first commit's arguments> <the amend's arguments>
  implementer "turn() { if [ \"\$1\" = 1 ]; then printf 'x\\n' >> a.txt; git commit -q -a $1; else git commit -q --amend $2; fi; result status=done; end_turn; }"
}
topic t8; setkv 'commit.subject_regex=^[A-Z]'; fixer '-m "add a line"' '-m "Add a line"'
run bash "$CONDUCTOR" "$TP"; expect "a subject that does not match the project's pattern is sent back" 0
is "and lands only once it matches, with the pattern shown upfront and on repair" "$(git -C "$CO" log -1 --format=%s t8) $(grep -cF 'commit.subject_regex=^[A-Z]' "$TP/delivery/sessions/s1-implementer-1/input.1.md") $(grep -cF '^[A-Z]' "$TP/delivery/sessions/s1-implementer-1.repair.1")" "Add a line 1 1"
topic t9; setkv 'commit.trailers=Signed-off-by'; fixer '-m "add a line"' '--no-edit -s'
run bash "$CONDUCTOR" "$TP"; expect "a commit without a trailer the project requires is sent back" 0
is "and lands only with it, shown upfront" "$(git -C "$CO" log -1 --format='%(trailers:key=Signed-off-by,valueonly)' t9 | grep -c .) $(grep -cF 'commit.trailers=Signed-off-by' "$TP/delivery/sessions/s1-implementer-1/input.1.md")" "1 1"
topic t10; setkv 'commit.forbid_trailers=Co-Authored-By'; fixer '-m "add a line" -m "Co-Authored-By: x <x@example.invalid>"' '-m "add a line"'
run bash "$CONDUCTOR" "$TP"; expect "a commit with a trailer the project forbids is sent back" 0
is "and lands only without it, shown upfront" "$(git -C "$CO" log -1 --format=%B t10 | grep -ci co-authored-by) $(grep -cF 'commit.forbid_trailers=Co-Authored-By' "$TP/delivery/sessions/s1-implementer-1/input.1.md")" "0 1"
topic t11 grow; fixer '-m "grow the file"' '-m "add a line"'
run bash "$CONDUCTOR" "$TP"; expect "a commit message that names a slice of the plan is sent back" 0
is "and lands only without the name" "$(git -C "$CO" log -1 --format=%s t11)" "add a line"

# each check on the implementer's work: broken on its first turn, made right when it is told
topic t12; BASE12=$(git -C "$CO" rev-parse HEAD); twice ':' 'printf "x\\n" >> a.txt; git commit -q -am "add a line"'
run bash "$CONDUCTOR" "$TP"; expect "done with no commit is sent back" 0
is "and lands once the commit is made" "$(git -C "$CO" rev-list --count "$BASE12..t12")" "1"
topic t44; implementer 'turn() { printf "it is all in one\n" > "$DIR/notes.md"; result status=done; end_turn; }'
run bash "$CONDUCTOR" "$TP"; expect "a slice of no commit at all, whatever the implementer says" 20
is "never completes" "$(kvf "$TP/delivery/park" reason) $(kinds | grep -c slice_done)" "checks_failed 0"
topic t13; twice ': > a.txt; git commit -q -am "empty the file"' 'printf "a\\nb\\nc\\n" > a.txt; git commit -q --amend -am "keep three lines"'
run bash "$CONDUCTOR" "$TP"; expect "a commit a slice gate finds red is sent back" 0
is "and the slice lands only with the gate green on its last commit" "$(green_on "$(git -C "$CO" rev-parse t13)")" "1"
topic t14; twice 'printf "x\\n" >> a.txt; git commit -q -am "add a line"; : > stray' 'rm stray'
run bash "$CONDUCTOR" "$TP"; expect "an untracked file no gate made is sent back" 0
is "and the slice lands only once it is gone" "$(ls "$CO" | grep -c stray)" "0"
topic t15; BASE15=$(git -C "$CO" rev-parse HEAD)
twice 'git checkout -q --detach; printf "x\\n" >> a.txt; git commit -q -am "add a line"' 'c=$(git rev-parse HEAD); git checkout -q t15; git merge -q --ff-only "$c"'
run bash "$CONDUCTOR" "$TP"; expect "commits made off the topic branch are sent back" 0
is "and the slice lands only with them on it" "$(git -C "$CO" rev-list --count "$BASE15..t15")" "1"
topic t16; setkv 'commit.subject_regex=^[A-Z]'; implementer "turn() { printf 'x\\n' >> a.txt; git commit -q -am \"add line \$1\"; result status=done; end_turn; }"
run bash "$CONDUCTOR" "$TP"; expect "work that still fails its checks after two repairs" 20
is "stops the topic" "$(kvf "$TP/delivery/park" reason) $(awk -F'\t' '$2 == "session" && /how=continue/ && !/outcome=running/' "$TP/delivery/ledger.tsv" | grep -c .)" "checks_failed 2"

topic t31; two_commits; BASE31=$(git -C "$CO" rev-parse HEAD)
run bash "$CONDUCTOR" "$TP"; expect "fewer commits than the slice lists: the implementer is asked" 0
is "and makes the one it had not" "$(git -C "$CO" rev-list --count "$BASE31..t31") $([ -e "$TP/delivery/sessions/s1-implementer-1.count" ] && echo asked)" "2 asked"
topic t32; two_commits; BASE32=$(git -C "$CO" rev-parse HEAD)
twice 'printf "x\\n" >> a.txt; git commit -q -am "count to four"' 'printf "one commit does both\\n" > "$DIR/notes.md"'
run bash "$CONDUCTOR" "$TP"; expect "an implementer that merged them on purpose and says so" 0
is "is asked once, and the review judges it" "$(git -C "$CO" rev-list --count "$BASE32..t32") $(ls "$TP/delivery/sessions/s1-implementer-1" | grep -c '^input')" "1 2"
topic t33; git init -q "$T/t33-wf"; git -C "$T/t33-wf" commit -q --allow-empty -m wf
printf 'path=%s\ncommit=%s\n' "$T/t33-wf" "$(git -C "$T/t33-wf" rev-parse HEAD)" > "$TP/delivery/workflow"; : > "$T/t33-wf/changed"
run bash "$CONDUCTOR" "$TP"; expect "a workflow checkout changed under a topic" 20
is "parks it before the slice starts" "$(kvf "$TP/delivery/park" reason) $(session_dirs s1 implementer)" "workflow_changed 0"
topic t34; git init -q "$T/t34-wf"; git -C "$T/t34-wf" commit -q --allow-empty -m wf
printf 'path=%s\ncommit=%s\n' "$T/t34-wf" "$(git -C "$T/t34-wf" rev-parse HEAD)" > "$TP/delivery/workflow"; git -C "$T/t34-wf" commit -q --allow-empty -m moved
run bash "$CONDUCTOR" "$TP"; expect "so does one moved to another commit" 20
topic t45; setkv 'prepare=false'
run bash "$CONDUCTOR" "$TP"; expect "a prepare command that fails where the topic starts parks it" 20
is "and no session is spent" "$(kvf "$TP/delivery/park" reason) $(session_dirs s1 implementer)" "prepare_failed 0"
topic t114; setkv 'prepare=true'; mkdir -m 500 "$TP/delivery/leftovers"; run bash "$CONDUCTOR" "$TP"
is "one that works, but what it left cannot be recorded, parks it too, with that error in the log the park names" "$RC $(kvf "$TP/delivery/park" reason) $(grep -c leftovers "$TP/delivery/prepare.log")" "20 prepare_failed 1"
topic t46; subst 's/-ge 2$/-ge 3/' "$TP/topic.kv" "$TP/delivery/topic.kv"
run bash "$CONDUCTOR" "$TP"; expect "slice gates red on the commit the topic starts from park it" 20
is "before any change" "$(kvf "$TP/delivery/park" reason) $(session_dirs s1 implementer)" "gates_red_at_start 0"
NO_CHECKOUT=1 topic t47; git -C "$T/t47-repo" worktree add -q --detach "$T/t47-review" main
bash "$ROOT/contract/anchor.sh" pin "$TP" product "$T/t47-review" > /dev/null; bash "$ROOT/contract/anchor.sh" add "$TP" product a.txt 1 1 one > /dev/null
printf 'ONE\ntwo\n' > "$T/t47-repo/a.txt"; git -C "$T/t47-repo" commit -q -am "the first line changes"; git -C "$T/t47-repo" worktree add -q -b t47 "$CO" main
run bash "$CONDUCTOR" "$TP"; expect "code the plan rests on, changed where the topic starts" 20
is "hands the plan back before any change, with no slice under way" "$(kvf "$TP/delivery/park" reason) $(hdr_cause "$TP/plan.amend") $(session_dirs s1 implementer) $(grep -c '^open: $' "$TP/plan.amend")" "plan_amend anchor 0 1"
topic t48; implementer 'turn() { quit; }'
run bash "$CONDUCTOR" "$TP"; expect "a step whose sessions keep failing parks the topic" 20
is "after three fresh ones, the failed one never asked again" \
  "$(kvf "$TP/delivery/park" reason) $(session_dirs s1 implementer) $(awk -F'\t' '$2 == "session" && /outcome=running/' "$TP/delivery/ledger.tsv" | tr '\t' '\n' | sed -n 's/^attempt=//p' | tr '\n' ' ')" "sessions_failed 3 1 2 3 "
topic t49; reviewer 'turn() { printf "the plan cannot hold here\n" > "$DIR/amend.md"; result status=done verdict=plan_amend; end_turn; }'
run bash "$CONDUCTOR" "$TP"; expect "a reviewer who finds the plan must change" 20
is "hands it back to planning" "$(kvf "$TP/delivery/park" reason) $(hdr_cause "$TP/plan.amend") $(grep -c 'reviewer of slice s1' "$TP/plan.amend")" "plan_amend reviewer 1"
is "saying where all of the reviewer's why is" "$(grep -c "in full in $TP/delivery/sessions/s1-reviewer-1/amend.md" "$TP/plan.amend")" "1"
is "and that slice s1 was under way" "$(sed -n 's/^open: //p' "$TP/plan.amend")" "s1"
is "and where the topic branch starts and where it stands" "$(sed -n 's/^base: //p;s/^tip: //p' "$TP/plan.amend" | tr '\n' ' ')" "$(git -C "$CO" merge-base main HEAD) $(git -C "$CO" rev-parse HEAD) "
sed '$d' "$TP/delivery/ledger.tsv" > "$TP/l" && mv "$TP/l" "$TP/delivery/ledger.tsv"; rm "$TP/delivery/park" "$TP/plan.amend"
run bash "$CONDUCTOR" "$TP"; expect "a conductor that stopped between recording that review and parking" 20
is "hands it back when started again" "$(kvf "$TP/delivery/park" reason) $(hdr_cause "$TP/plan.amend")" "plan_amend reviewer"
printf 'and a closing line\n' >> "$TP/plan/slices/s1.md"; rm "$TP/plan.amend"; answered; reviewer "$(cat "$T/reviewer")"
run bash "$CONDUCTOR" "$TP"; expect "amended and launched again" 0
is "the slice under way goes back to its implementer, and a fresh review judges it from the first round" \
  "$(grep -c 'input=amended' "$TP/delivery/ledger.tsv") $(reviews)" "1 plan_amend conforms "
topic t50; cat > "$T/t50.impl" <<'EOF'
turn() { printf 'x\n' >> a.txt; git commit -q -am "made by the slice's own"; result status=done; end_turn; }
EOF
setkv "slice.s1.implementer.model=$T/t50.impl"
run bash "$CONDUCTOR" "$TP"; expect "a slice with a model of its own" 0
is "runs on it" "$(git -C "$CO" log -1 --format=%s t50)" "made by the slice's own"
topic t51; two_commits; setkv 'prepare=printf p > prepared'; subst 's/^gate.slice.lines=/gate.slice.lines=test -e prepared \&\& /' "$TP/topic.kv" "$TP/delivery/topic.kv"
implementer 'turn() { printf "x\n" >> a.txt; git commit -q -am "count to three"; printf "y\n" >> a.txt; git commit -q -am "and four"; result status=done; end_turn; }'
run bash "$CONDUCTOR" "$TP"; expect "commits no gate was run on" 0
is "each get their record: the one before the tip in a clean checkout of its own, prepared first" \
  "$(awk -F'\t' -v c="$(git -C "$CO" rev-parse t51~1)" '$6 == c && $3 == 0 { print $10 }' "$TP/delivery/gates.tsv" | sort -u)" "$T/t51-repo-t51-check"
topic t51b; setkv 'prepare=printf p > prepared'; setkv 'gate.slice.gen=test -e prepared && { [ -e gen ] || printf x > gen; }'
implementer 'turn() { printf "x\n" >> a.txt; git commit -q -am "one"; printf "y\n" > gen; git add gen; git commit -q -m "add gen"; printf "z\n" >> a.txt; git commit -q -am "three"; result status=done; end_turn; }'
run bash "$CONDUCTOR" "$TP"; expect "a leftover colliding with a later non-tip commit still gates each commit in a fresh prepared checkout" 0
is "the second commit gets its own green record" "$(awk -F'\t' -v c="$(git -C "$CO" rev-parse t51b~1)" '$2 == "slice.gen" && $3 == 0 && $6 == c' "$TP/delivery/gates.tsv" | grep -c .)" "1"
topic t51c; printf 's1' > "$TP/plan/order"
implementer 'turn() { if [ "$1" = 1 ]; then printf "x\n" >> a.txt; git commit -q -am "work on s1"; else git commit -q --amend -m "work on feature"; fi; result status=done; end_turn; }'
run bash "$CONDUCTOR" "$TP"; is "an order file without a trailing newline still catches its last slice id in commit messages" "$RC $(grep -c $'\tinput=repair\t' "$TP/delivery/ledger.tsv")" "0 1"
topic t101
implementer 'turn() { if [ "$1" = 1 ]; then result status=done; else printf "which repair scope?\n" > "$DIR/question.md"; result status=blocked; fi; end_turn; }'
run bash "$CONDUCTOR" "$TP"
is "a repair that needs the owner stops after its first answer" "$RC $(kvf "$TP/delivery/park" reason) $(awk -F'\t' '$2 == "session" && /input=repair/ && /outcome=running/ { n++ } END { print n+0 }' "$TP/delivery/ledger.tsv") $(kinds | grep -c slice_done)" "20 blocked 1 0"
topic t102
implementer 'turn() { if [ "$1" = 1 ]; then result status=done; else printf "the repair cannot hold\n" > "$DIR/amend.md"; result status=plan_amend; fi; end_turn; }'
run bash "$CONDUCTOR" "$TP"
is "a repair can hand the plan back instead of exhausting repairs" "$RC $(kvf "$TP/delivery/park" reason) $(hdr_cause "$TP/plan.amend") $(kinds | grep -c slice_done)" "20 plan_amend implementer 0"
topic t103; printf '1\tslice.old\t1\t0\tb\th\th\t1\t1\tc\t/old/stale.log\tf\n' > "$TP/delivery/gates.tsv"
setkv 'gate.slice.dirty=! test -e trigger || test -e cleaned || printf dirty >> a.txt'
implementer 'turn() { if [ "$1" = 1 ]; then printf "x\n" >> a.txt; : > trigger; git add a.txt trigger; git commit -q -m "add trigger"; else git checkout -q -- a.txt; : > cleaned; git add cleaned; git commit -q --amend --no-edit; fi; result status=done; end_turn; }'
run bash "$CONDUCTOR" "$TP"
is "a gate that exits 0 with a dirty tree hands repair fill.log, not a stale historical log" \
  "$RC $(grep -c 'not clean or HEAD moved' "$TP/delivery/sessions/s1-implementer-1.repair.1") $(grep -c '/old/stale.log' "$TP/delivery/sessions/s1-implementer-1.repair.1")" "0 1 0"
topic t104; printf 's1\ns2\n' > "$TP/plan/order"; cp "$TP/plan/slices/s1.md" "$TP/plan/slices/s2.md"
implementer 'turn() { if [ "$(basename "$DIR")" = s1-implementer-1 ]; then printf "1\n" >> a.txt; git commit -q -am "first part"; git rev-parse HEAD > "$DIR/../../s1_sha"
  elif [ "$1" = 1 ]; then printf "2\n" >> a.txt; git commit -q --amend -m "rewrote first"; else git reset -q --hard "$(cat "$DIR/../../s1_sha")"; printf "2\n" >> a.txt; git commit -q -am "second part"; fi; result status=done; end_turn; }'
run bash "$CONDUCTOR" "$TP"
is "amending an earlier slice's commit fails the base-ancestor check and triggers repair" \
  "$RC $(grep -c 'no longer on top of' "$TP/delivery/sessions/s2-implementer-1.repair.1")" "0 1"

fi; section_end
if section resume; then
echo "taking work up again"
topic t18; twice 'say "API Error: 529 Overloaded"; end_turn; return' 'printf "x\\n" >> a.txt; git commit -q -am "add a line"'
run bash "$REAL_CONDUCTOR" "$TP"; expect "a step the backend hands back parks the topic" 20
is "with its session kept" "$(kvf "$TP/delivery/park" reason) $(kvf "$TP/delivery/sessions/s1-implementer-1/session.kv" state)" "overloaded held"
answered; run bash "$REAL_CONDUCTOR" "$TP"; expect "launched again, the step is taken up" 0
is "in the same session" "$(session_dirs s1 implementer) $(awk -F'\t' '$2 == "session" && /how=wait/ && /outcome=done/' "$TP/delivery/ledger.tsv" | grep -c .)" "1 1"
topic t18b
implementer 'turn() { case $(basename "$DIR") in s1-implementer-1) say "API Error: 529 Overloaded"; end_turn ;; *) printf "x\n" >> a.txt; git commit -q -am "add a line"; result status=done; end_turn ;; esac; }'
run bash "$REAL_CONDUCTOR" "$TP"; is "handed back and parked" "$RC $(kvf "$TP/delivery/park" reason) $(kvf "$TP/delivery/sessions/s1-implementer-1/session.kv" state)" "20 overloaded held"
bash "$ROOT/runner/run.sh" stop "$TP/delivery/sessions/s1-implementer-1" > /dev/null 2>&1; answered
run bash "$REAL_CONDUCTOR" "$TP"; is "ended by run.sh stop, the step retries in a fresh session instead of re-parking" "$RC $(session_dirs s1 implementer)" "0 2"
topic t22; implementer 'turn() { sleep 2; printf "x\n" >> a.txt; git commit -q -am "add a line"; result status=done; end_turn; }'
kill_during "$TP/delivery/sessions/s1-implementer-1/input.1.md" dies
run bash "$CONDUCTOR" "$TP"; expect "when the step's session died with the conductor, started again" 0
is "the step is done in a fresh session" "$(session_dirs s1 implementer)" "2"
is "given the progress file the slice's first session was given" "$(cat "$TP"/delivery/sessions/s1-implementer-[12].input | grep -o "$TP/delivery/progress/[^\`]*" | sort -u) $(grep -l "$TP/delivery/progress/s1.md" "$TP"/delivery/sessions/s1-implementer-[12].input | grep -c .)" "$TP/delivery/progress/s1.md 2"
topic t23; reviewer "turn() { if [ \"\$(basename \"\$DIR\")\" = s1-reviewer-1 ]; then $(finding 1 blocking) result status=done verdict=findings finding.1=blocking; else result status=done verdict=conforms; fi; end_turn; }"
implementer 'turn() { [ "$1" = 1 ] || sleep 2; printf "x\n" >> a.txt; git commit -q -am "add line $1"; result status=done; end_turn; }'
kill_during "$TP/delivery/sessions/s1-implementer-1/input.2.md"
run bash "$CONDUCTOR" "$TP"; expect "a conductor killed while a fix runs, started again" 0
is "takes the fix up by waiting on it, rather than sending it again, and reviews nothing twice" \
  "$(grep -c 'dir=s1-implementer-1.how=wait.*outcome=done' "$TP/delivery/ledger.tsv")$([ -e "$TP/delivery/sessions/s1-implementer-1/input.3.md" ] && echo resent) $(awk -F'\t' '$2 == "review"' "$TP/delivery/ledger.tsv" | tr '\t' '\n' | sed -n 's/^round=//p' | tr '\n' ' ')" "1 1 2 "
topic t20; twice 'printf "which option?\\n" > "$DIR/question.md"; result status=blocked; end_turn; return' 'printf "x\\n" >> a.txt; git commit -q -am "add a line"'
run bash "$CONDUCTOR" "$TP"; expect "an implementer that needs the owner parks the topic" 20
is "for his ruling" "$(kvf "$TP/delivery/park" reason)" "blocked"
mkdir -p "$TP/delivery/rulings"; printf 'park: %s\nscope: slice\n\nthe second\n' "$(kvf "$TP/delivery/park" id)" > "$TP/delivery/rulings/s1.1.md"; answered
run bash "$CONDUCTOR" "$TP"; expect "once he rules, the slice goes on" 0
is "in the same session, which is given his ruling" "$(session_dirs s1 implementer) $(grep -c "rulings/s1.1.md" "$TP/delivery/sessions/s1-implementer-1/input.2.md")" "1 1"
topic t24; implementer 'turn() { printf "which option?\n" > "$DIR/question.md"; result status=blocked; end_turn; }'
run bash "$CONDUCTOR" "$TP"; mkdir -p "$TP/delivery/rulings"; printf 'park: %s\nscope: slice\n\nthe second\n' "$(kvf "$TP/delivery/park" id)" > "$TP/delivery/rulings/s1.1.md"; answered
run bash "$CONDUCTOR" "$TP"; expect "an implementer still blocked after the ruling parks again" 20
is "with a question of its own, the ruling given once" "$(kvf "$TP/delivery/park" reason) $(kvf "$TP/delivery/park" resolved) $(ls "$TP/delivery/sessions/s1-implementer-1" | grep -c '^input')" "blocked 0 2"
topic t27; implementer 'turn() { : > "$DIR/../../stop"; printf "x\n" >> a.txt; git commit -q -am "add a line"; result status=done; end_turn; }'
run bash "$CONDUCTOR" "$TP"; expect "a stop asked for while a step runs lets that step finish" 20
is "and parks the topic before the next one" "$(kvf "$TP/delivery/park" reason) $(ls "$TP/delivery/sessions" | grep -c reviewer)" "operator_stop 0"
answered; run bash "$CONDUCTOR" "$TP"; expect "launched again, it goes on from there" 0
is "with the implementer's step kept" "$(session_dirs s1 implementer)" "1"
topic t27b
implementer 'turn() { if [ "$1" = 1 ]; then : > "$DIR/../../stop"; printf "x\n" >> a.txt; git commit -q -am "initial"; else printf "ruled\n" >> a.txt; git commit -q -am "apply ruling"; fi; result status=done; end_turn; }'
reviewer 'turn() { grep -qx ruled a.txt && result status=done verdict=conforms || { mkdir -p "$DIR/findings"; printf "class: blocking\ntitle: t\n\nbody\n" > "$DIR/findings/1.md"; result status=done verdict=findings finding.1=blocking; }; end_turn; }'
run bash "$CONDUCTOR" "$TP"; bash "$LAUNCH" rule "$TP" --text "add ruled line" > /dev/null; answered
run bash "$CONDUCTOR" "$TP"
is "a ruling entered on operator_stop goes to the kept implementer before review runs" \
  "$RC $(session_dirs s1 implementer) $(reviews)$(grep -c 'rulings/s1\.1\.md' "$TP/delivery/sessions/s1-implementer-1/input.2.md") $(awk -F'\t' '$2 == "session" && /\toutcome=running$/ { for (i = 6; i <= NF; i++) if ($i ~ /^input=/) printf "%s ", substr($i, 7) }' "$TP/delivery/ledger.tsv")" \
  "0 1 conforms 1 implement ruled review "
topic t27c; H27=$(git -C "$CO" rev-parse HEAD)
printf '1\tlaunch\t-\t%s\th\n2\tstart_check\t-\t%s\th\n3\tpark\ts1\t%s\th\treason=operator_stop\tstep=implement\tstop\n' "$H27" "$H27" "$H27" > "$TP/delivery/ledger.tsv"
printf 'reason=operator_stop\nslice=s1\nstep=implement\nt=3\nid=3.1\nnotified=1\nresolved=0\ndetail=stop\n' > "$TP/delivery/park"
bash "$LAUNCH" rule "$TP" --text "start with this" > /dev/null; answered
run bash "$CONDUCTOR" "$TP"
is "a ruling entered on operator_stop before slice s1's implementer started is not sent a second time" \
  "$RC $(session_dirs s1 implementer) $(grep -c 'rulings/s1\.1\.md' "$TP/delivery/sessions/s1-implementer-1/input.1.md") $([ -e "$TP/delivery/sessions/s1-implementer-1/input.2.md" ] && echo dup || echo once)" \
  "0 1 1 once"
topic t27d; printf 'commit: 1 second slice\n\n## What\n\nadd one more\n\n## Why\n\nneed\n\n## Self-check\n\ncase two\n' > "$TP/plan/slices/s2.md"; printf 's2\n' >> "$TP/plan/order"
reviewer 'turn() { [ "$(basename "$DIR")" != s1-reviewer-1 ] || : > "$DIR/../../stop"; result status=done verdict=conforms; end_turn; }'
run bash "$CONDUCTOR" "$TP"
is "a stop arriving during a slice's review parks between slices with no stale slice or step" \
  "$RC $(kvf "$TP/delivery/park" reason) $(kvf "$TP/delivery/park" slice) $(kvf "$TP/delivery/park" step)" "20 operator_stop - -"
bash "$LAUNCH" rule "$TP" --text "for next slice" > /dev/null; answered; run bash "$CONDUCTOR" "$TP"
is "and a ruling on that between-slice park is topic-scoped and reaches the next slice" \
  "$RC $(ls "$TP/delivery/rulings" | tr '\n' ' ')$(grep -c 'rulings/topic\.1\.md' "$TP/delivery/sessions/s2-implementer-1/input.1.md")" "0 topic.1.md 1"
topic t27e
reviewer 'turn() { [ "$(basename "$DIR")" != s1-reviewer-1 ] || : > "$DIR/../../stop"; result status=done verdict=conforms; end_turn; }'
run bash "$CONDUCTOR" "$TP"
is "a stop arriving during the last slice's review parks before landing and clears the stop file" \
  "$RC $(kvf "$TP/delivery/park" reason) $(kvf "$TP/delivery/park" slice) $(kvf "$TP/delivery/park" step) $(kinds | tr ' ' '\n' | grep -c '^await_approval$')$([ -e "$TP/delivery/stop" ] && echo ' left')" \
  "20 operator_stop - - 0"
answered; run bash "$CONDUCTOR" "$TP"
is "resumed, it proceeds to approval" "$RC $(tail -1 "$TP/delivery/ledger.tsv" | cut -f2)" "0 await_approval"
topic t71; implementer 'turn() { printf "the owner wants it otherwise\n" > "$DIR/../../amend"; printf "x\n" >> a.txt; git commit -q -am "add a line"; result status=done; end_turn; }'
run bash "$CONDUCTOR" "$TP"; expect "the owner handing the plan back while a step runs lets that step finish" 20
is "and hands it back before the next one, in his words" \
  "$(kvf "$TP/delivery/park" reason) $(hdr_cause "$TP/plan.amend") $(grep -c 'wants it otherwise' "$TP/plan.amend") $(ls "$TP/delivery/sessions" | grep -c reviewer)$([ -e "$TP/delivery/amend" ] && echo ' still asked')" "plan_amend owner 1 0"
topic t72; run bash "$CONDUCTOR" "$TP"; bash "$HERE/launch.sh" amend "$TP" --text "one line more" > /dev/null
run bash "$CONDUCTOR" "$TP"; expect "handed back while it waits for approval, the plan goes back at the next launch" 20
is "in his words, the approval not asked for again" \
  "$(kvf "$TP/delivery/park" reason) $(hdr_cause "$TP/plan.amend") $(grep -c 'one line more' "$TP/plan.amend") $(kinds | tr ' ' '\n' | grep -c '^await_approval$')" "plan_amend owner 1 1"
is "with no slice under way" "$(grep -c '^open: $' "$TP/plan.amend")" "1"
current_commit_counts() { # <label>: status --slices counts each slice's current commits; t80's two slices list one each
  run bash "$LAUNCH" status "$TP" --slices
  is "$1: status counts current commits from each current base" "$RC $(awk '$1 == "s1" || $1 == "s2" { printf "%s ", $3 }' <<< "$OUT")" "0 1/1 1/1 "
}
topic t80; printf 'commit: 1 one line more\n\n## What\n\nadd a line\n\n## Why\n\nthe need\n\n## Self-check\n\ncase four\n' > "$TP/plan/slices/s2.md"; printf 's2\n' >> "$TP/plan/order"
run bash "$CONDUCTOR" "$TP"; OLD80=$(git -C "$CO" rev-parse HEAD); TIP80=$(awk -F'\t' '$2 == "slice_done" && $3 == "s1" { print $4 }' "$TP/delivery/ledger.tsv")
current_commit_counts "both slices initially complete"
printf 's1\n' > "$TP/plan/order"; run bash "$HERE/launch.sh" redo "$TP" --from s2 --text x; expect "a slice the plan's order does not hold is not done again" 1
printf 's1\ns2\ns3\n' > "$TP/plan/order"; run bash "$HERE/launch.sh" redo "$TP" --from s3 --text x; expect "nor one that has not begun" 1
printf 's1\ns2\n' > "$TP/plan/order"; printf 'pid=%s\nstart=%s\n' $$ "$(bash -c '. "$1/runner/lib/platform.sh"; plat_starttime "$2"' _ "$ROOT" $$)" > "$TP/delivery/supervisor"
run bash "$HERE/launch.sh" redo "$TP" --from s2 --text x; expect "nor the slices of a topic that runs" 1
mkdir -p "$TP/delivery/progress" "$TP/delivery/sessions/s2-empty"; : > "$TP/delivery/progress/s1.md"; : > "$TP/delivery/progress/s2.md"   # what each slice's sessions kept
rm "$TP/delivery/supervisor"; run bash "$HERE/launch.sh" redo "$TP" --from s2 --text "do s2 again"; expect "the owner may have slices done again" 0
run bash "$CONDUCTOR" "$TP"; expect "launched, the topic does them again" 0
is "from s2 on: s1 stays done, s2 begins afresh, and the approval is asked for again" \
  "$(ls "$TP/delivery/sessions" | grep -c '^s1-implementer-[0-9]*$') $(awk -F'\t' '$2 == "session" && /\tdir=s2-implementer-2\t/ && /\tinput=implement\t/' "$TP/delivery/ledger.tsv" | grep -c .) $(kinds | tr ' ' '\n' | grep -c '^await_approval$')" "1 1 2"
is "on the branch as s1 left it, what it held kept where the notes say, with his words" \
  "$(git -C "$CO" rev-list --count "$TIP80..HEAD") $(git -C "$CO" rev-parse "$(sed -n 's#^What was made before is kept at \([^:]*\):.*#\1#p' "$TP/delivery/notes.md")") $(grep -c 'do s2 again' "$TP/delivery/notes.md")" "1 $OLD80 1"
is "the progress of the slice done again is set aside with what it made, and the slice kept keeps its own" "$(ls "$TP/delivery/progress" | sed 's/^s2\.[0-9]*\.[0-9]*\.md$/s2.kept/' | tr '\n' ' ')" "s1.md s2.kept "
current_commit_counts "the first replacement slice complete"
run bash "$HERE/launch.sh" redo "$TP" --from s1 --text "do both again"; expect "the owner may have the whole two-slice suffix done again" 0
run bash "$CONDUCTOR" "$TP"; expect "launched, both replacement slices complete" 0
current_commit_counts "the whole redone suffix complete"
run bash "$LAUNCH" status "$TP" --slices
is "all five commit audit rows and the other slice counters survive both redos" \
  "$(awk -F'\t' '$2 == "commit" { n++ } END { print n + 0 }' "$TP/delivery/ledger.tsv") $(awk '$1 == "s1" { print $4, $5, $6, $7 }' <<< "$OUT") $(awk '$1 == "s2" { print $4, $5, $6, $7 }' <<< "$OUT")" \
  "5 4 0 0 2 6 0 0 3"
topic t105; run bash "$CONDUCTOR" "$TP"; bash "$LAUNCH" redo "$TP" --from s1 --text again > /dev/null; : > "$TP/delivery/stop"; run bash "$CONDUCTOR" "$TP"
run bash "$LAUNCH" redo "$TP" --from s1 --text "and again"; expect "a slice done again and not begun since is not done again" 1
bash "$LAUNCH" amend "$TP" --text "one line more" > /dev/null; run bash "$CONDUCTOR" "$TP"
is "and the plan handed back then names no slice under way" "$(kvf "$TP/delivery/park" reason) $(grep -c '^open: $' "$TP/plan.amend")" "plan_amend 1"
topic t30
reviewer "turn() { if [ \"\$(basename \"\$DIR\")\" = s1-reviewer-1 ]; then : > \"\$DIR/../../stop\"; $(finding 1 blocking) result status=done verdict=findings finding.1=blocking; else result status=done verdict=conforms; fi; end_turn; }"
run bash "$CONDUCTOR" "$TP"; expect "a stop asked for during a review parks the topic" 20
is "before the fix is sent" "$(ls "$TP/delivery/sessions/s1-implementer-1" | grep -c '^input')" "1"
answered; run bash "$CONDUCTOR" "$TP"; expect "launched again, the fix is sent and the slice completes" 0
is "after a second review" "$(reviews)" "findings conforms "
topic t21; implementer 'turn() { if [ "$1" -eq 1 ]; then printf "the order cannot hold\n" > "$DIR/amend.md"; result status=plan_amend; else printf "x\n" >> a.txt; git commit -q -am "add line $1"; result status=done; fi; end_turn; }'
run bash "$CONDUCTOR" "$TP"; expect "an implementer that finds the plan cannot be followed" 20
is "hands it back to planning" "$(kvf "$TP/delivery/park" reason) $(hdr_cause "$TP/plan.amend") $(grep -c 'implementer of slice s1' "$TP/plan.amend")" "plan_amend implementer 1"
is "saying where all of the implementer's why is" "$(grep -c "in full in $TP/delivery/sessions/s1-implementer-1/amend.md" "$TP/plan.amend")" "1"
printf 'and a closing line\n' >> "$TP/plan/slices/s1.md"; rm "$TP/plan.amend"; answered
run bash "$CONDUCTOR" "$TP"; expect "amended and launched again, the implementer who handed it back" 0
is "goes on with the plan as it is now, in its own session" "$(session_dirs s1 implementer) $(grep -c 'input=amended' "$TP/delivery/ledger.tsv")" "1 1"
topic t108; reviewer "turn() { case \$(basename \"\$DIR\") in s1-reviewer-1) $(finding 1 blocking) result status=done verdict=findings finding.1=blocking ;; *) $(finding 2 rule) result status=done verdict=conforms finding.2=rule ;; esac; end_turn; }"
implementer 'turn() { case $(basename "$DIR"):$1 in s1-implementer-1:[12]) printf "x%s\n" "$1" >> a.txt; git commit -q -am "line $1"; result status=done ;; s1-implementer-1:*) quit ;; *) result status=done ;; esac; end_turn; }'
run bash "$CONDUCTOR" "$TP"; answered; run bash "$CONDUCTOR" "$TP"
is "a fix done in a session a later step lost is taken as done, in the session that goes on" "$RC $(kinds | tr ' ' '\n' | grep -c '^slice_done$')" "0 1"
topic t81; mv "$WF/runner/run.sh" "$WF/runner/run.s2.sh"
printf '#!/bin/bash\n[ "$1" != stop ] || exit 2\nexec bash "%s" "$@"\n' "$WF/runner/run.s2.sh" > "$WF/runner/run.sh"
run bash "$CONDUCTOR" "$TP"; mv "$WF/runner/run.s2.sh" "$WF/runner/run.sh"
is "a failed session stop parks without recording slice_done" "$RC $(kvf "$TP/delivery/park" reason) $(kinds | grep -c slice_done)" "20 session_unreadable 0"
answered; run bash "$CONDUCTOR" "$TP"; expect "once stop succeeds on restart, the slice completes" 0
# changing implementer effort/model replaces a live idle session cleanly on continuation
topic t82; implementer 'turn() { if [ "$1" = 1 ] && [ "$(basename "$DIR")" = s1-implementer-1 ]; then printf "x\n" >> a.txt; git commit -q -am "part 1"; printf "which?\n" > "$DIR/question.md"; result status=blocked; else printf "y\n" >> a.txt; git commit -q -am "part 2"; result status=done; fi; end_turn; }'
run bash "$CONDUCTOR" "$TP"; expect "implementer parks blocked with its session idle" 20
subst 's/^implementer\.effort=.*/implementer.effort=xhigh/' "$TP/topic.kv" "$TP/delivery/topic.kv"
mkdir -p "$TP/delivery/rulings"; printf 'park: %s\nscope: slice\n\nuse option b\n' "$(kvf "$TP/delivery/park" id)" > "$TP/delivery/rulings/s1.1.md"; answered
run bash "$CONDUCTOR" "$TP"
is "config change ends the old idle session and finishes in a fresh session with the new effort" \
  "$RC $(session_dirs s1 implementer) $(kvf "$TP/delivery/sessions/s1-implementer-1/session.kv" state) $(kvf "$TP/delivery/sessions/s1-implementer-2/session.kv" effort)" "0 2 ended xhigh"
topic t82b; reviewer "turn() { case \$(basename \"\$DIR\") in s1-reviewer-[12]) $(finding 1 blocking) result status=done verdict=findings finding.1=blocking ;; *) result status=done verdict=conforms ;; esac; end_turn; }"
run bash "$CONDUCTOR" "$TP"; subst 's/^implementer\.effort=.*/implementer.effort=xhigh/' "$TP/topic.kv" "$TP/delivery/topic.kv"
mkdir -p "$TP/delivery/rulings"; printf 'park: %s\nscope: slice\n\nfix it\n' "$(kvf "$TP/delivery/park" id)" > "$TP/delivery/rulings/s1.1.md"; answered; run bash "$CONDUCTOR" "$TP"
is "a refused continuation on config change rewrites replayed fix output paths to the new session" \
  "$RC $(session_dirs s1 implementer) $(grep -cE 's1-implementer-1/(notes|question|amend)\.md' "$TP/delivery/sessions/s1-implementer-2/input.1.md") $(grep -c 's1-implementer-2/notes\.md' "$TP/delivery/sessions/s1-implementer-2/input.1.md") $(grep -c 's1-implementer-2/question\.md' "$TP/delivery/sessions/s1-implementer-2/input.1.md") $(grep -c 's1-implementer-2/amend\.md' "$TP/delivery/sessions/s1-implementer-2/input.1.md")" \
  "0 2 0 2 2 2"
topic t83; printf 's1\ns2\n' > "$TP/plan/order"; cp "$TP/plan/slices/s1.md" "$TP/plan/slices/s2.md"
implementer 'turn() { printf "x\n" >> a.txt; git commit -q -am "work"; [ "$(basename "$DIR")" != s2-implementer-1 ] || { printf "q\n" > "$DIR/question.md"; result status=blocked; end_turn; return; }; result status=done; end_turn; }'
run bash "$CONDUCTOR" "$TP"; GOOD83=$(git -C "$CO" rev-parse HEAD)
git -C "$CO" checkout -q --orphan rewritten && git -C "$CO" commit -q -m "rewritten" && git -C "$CO" branch -f t83 HEAD && git -C "$CO" checkout -q t83; RW=$(git -C "$CO" rev-parse HEAD)
run bash "$LAUNCH" redo "$TP" --from s2 --text "retry"; rc_lr=$RC
printf 'from: s2\n\nretry\n' > "$TP/delivery/redo"; run bash "$CONDUCTOR" "$TP"
is "redo refuses without stamping redo state when prior tip is not an ancestor of HEAD" \
  "$rc_lr $RC $(kvf "$TP/delivery/park" reason) $(git -C "$CO" rev-parse HEAD)" "1 20 checkout_failed $RW"
git -C "$CO" reset -q --hard "$GOOD83"; answered; run bash "$CONDUCTOR" "$TP"
is "and succeeds once the branch is restored" "$RC $(kinds | grep -c 'redo')" "0 1"

# redo invalidates slice and landing rulings, notes, review notes, accepted findings, unreviewed fixes and adoptions while preserving earlier slices and topic rulings
topic t84; printf 's1\ns2\n' > "$TP/plan/order"; cp "$TP/plan/slices/s1.md" "$TP/plan/slices/s2.md"
setkv "gate.final.ok=test -e '$T/t84-ok'"
implementer "turn() { case \$(basename \"\$DIR\"):\$1 in
  s1-implementer-1:1) printf 's1\n' >> a.txt; git commit -q -am 'first work'; printf 'from s1\n\n## custom heading\n\nkept body\n' > \"\$DIR/notes.md\"; printf 'which?\n' > \"\$DIR/question.md\"; result status=blocked ;;
  s2-implementer-1:1) printf 's2 old\n' >> a.txt; git commit -q -am 'second old'; printf 'OLD s2\n\n## custom heading\n\nold body\n' > \"\$DIR/notes.md\"; result status=done ;;
  land-implementer-1:1) : > '$T/t84-ok'; printf 'mend\n' >> a.txt; git commit -q -am 'old mend'; printf 'OLD mend\n' > \"\$DIR/notes.md\"; result status=done ;;
  s2-implementer-2:1) printf 's2 new\n' >> a.txt; git commit -q -am 'second new'; printf 'NEW s2\n' > \"\$DIR/notes.md\"; result status=done ;;
  *) printf 'fix %s\n' \"\$1\" >> a.txt; git commit -q -am \"fix \$1\"; result status=done ;;
esac; end_turn; }"
reviewer "turn() { case \$(basename \"\$DIR\") in
  s1-reviewer-[12]|s2-reviewer-[12]|land-reviewer-[12]) $(finding 1 blocking) $(finding 2 note) result status=done verdict=findings finding.1=blocking finding.2=note ;;
  s2-reviewer-3) $(finding 3 rule) result status=done verdict=conforms finding.3=rule ;;
  s2-reviewer-[45]) $(finding 1 blocking) result status=done verdict=findings finding.1=blocking ;;
  *) result status=done verdict=conforms ;;
esac; end_turn; }"
run bash "$CONDUCTOR" "$TP"; bash "$LAUNCH" rule "$TP" --topic --text "topic invariant" > /dev/null; answered
run bash "$CONDUCTOR" "$TP"; bash "$LAUNCH" rule "$TP" --accept --text "keep s1" > /dev/null; answered
run bash "$CONDUCTOR" "$TP"; bash "$LAUNCH" rule "$TP" --text "old s2 rule" > /dev/null; answered
run bash "$CONDUCTOR" "$TP"; bash "$LAUNCH" rule "$TP" --accept --text "accept old mend" > /dev/null; answered
run bash "$CONDUCTOR" "$TP"; expect "t84 reaches approval before redo" 0
git -C "$CO" commit -q --allow-empty -m "outside before redo"; run bash "$CONDUCTOR" "$TP"
bash "$LAUNCH" rule "$TP" --topic --text "adopt pre-redo" > /dev/null; answered; run bash "$CONDUCTOR" "$TP"
run bash "$LAUNCH" redo "$TP" --from s2 --text "start s2 over"
is "redo warns of slice and landing rulings that will stop holding, and not earlier or topic rulings" \
  "$RC $(grep -c 's2\.1\.md' <<< "$OUT") $(grep -c 'land\.1\.md' <<< "$OUT") $(grep -c 's1\.1\.md' <<< "$OUT") $(grep -c 'topic\.1\.md' <<< "$OUT")" "0 1 1 0 0"
run bash "$CONDUCTOR" "$TP"; bash "$LAUNCH" rule "$TP" --text "new s2 rule" > /dev/null; answered
run bash "$CONDUCTOR" "$TP"; expect "redone s2 reaches approval" 0
is "new s2 sessions get topic and new s2 rulings, never old s2 ruling" \
  "$(grep -c 'rulings/topic\.1\.md' "$TP/delivery/sessions/s2-implementer-2/input.1.md") $(grep -c 'rulings/s2\.1\.md' "$TP/delivery/sessions/s2-implementer-2/input.1.md") $(grep -c 'rulings/s2\.2\.md' "$TP/delivery/sessions/s2-reviewer-6/input.1.md") $(grep -c 'rulings/s2\.1\.md' "$TP/delivery/sessions/s2-reviewer-6/input.1.md")" "1 0 1 0"
is "post-redo review and rereview both receive delivery/notes.md while keeping the current implementer notes path" \
  "$(grep -cF "$TP/delivery/notes.md" "$TP/delivery/sessions/s2-reviewer-4/input.1.md") $(grep -cF "$TP/delivery/notes.md" "$TP/delivery/sessions/s2-reviewer-5/input.1.md") $(grep -cF "$TP/delivery/sessions/s2-implementer-2/notes.md" "$TP/delivery/sessions/s2-reviewer-4/input.1.md")" "1 1 1"
is "notes.md keeps s1 and its custom heading, drops old s2 and old mend, and uses the stricter redo wording" \
  "$(grep -c 'from s1' "$TP/delivery/notes.md") $(grep -c '^## custom heading$' "$TP/delivery/notes.md") $(grep -c 'NEW s2' "$TP/delivery/notes.md") $(grep -c 'OLD s2' "$TP/delivery/notes.md") $(grep -c 'OLD mend' "$TP/delivery/notes.md") $(grep -c 'take from it only what the plan or the words above ask for' "$TP/delivery/notes.md")" "1 1 1 0 0 1"
L84=$(bash "$LAUNCH" status "$TP" --land)
is "status --land keeps s1 and topic records while dropping redone s2 and pre-redo landing records" \
  "$(grep -c 's1-reviewer-[12]/findings/2\.md' <<< "$L84") $(grep -c 's2-reviewer-[12]/findings/2\.md' <<< "$L84") $(grep -c 'land-reviewer-[12]/findings/2\.md' <<< "$L84") $(grep -c 'accepted by s1\.1\.md' <<< "$L84") $(grep -c 'accepted by land\.1\.md' <<< "$L84") $(grep -c 'after s2-reviewer-3' <<< "$L84") $(grep -c '  added: ' <<< "$L84") $(grep -c '  s1\.1\.md:' <<< "$L84") $(grep -c '  topic\.1\.md:' <<< "$L84") $(grep -c '  s2\.2\.md:' <<< "$L84") $(grep -c '  s2\.1\.md:' <<< "$L84") $(grep -c '  land\.1\.md:' <<< "$L84")" \
  "2 0 0 1 0 0 0 1 1 1 0 0"
: > "$TP/delivery/notes.md"; L84_0=$(bash "$LAUNCH" status "$TP" --land)
awk 'BEGIN { for (i = 1; i <= 2000; i++) print "bulk note line " i }' > "$TP/delivery/notes.md"
L84_N=$(bash "$LAUNCH" status "$TP" --land)
is "status --land adds one line for a large notes.md while keeping commits, notes, accepted findings and rulings" \
  "$(( $(awk 'END { print NR }' <<< "$L84_N") - $(awk 'END { print NR }' <<< "$L84_0") )) $(grep -cF "  $TP/delivery/notes.md (2000 lines)" <<< "$L84_N") $(grep -c 'bulk note line' <<< "$L84_N") $(grep -c 'first work' <<< "$L84_N") $(grep -c 'second new' <<< "$L84_N") $(grep -c 's1-reviewer-[12]/findings/2\.md' <<< "$L84_N") $(grep -c 'accepted by s1\.1\.md' <<< "$L84_N") $(grep -c '  topic\.1\.md:' <<< "$L84_N")" \
  "1 1 0 1 1 2 1 1"

# redo before amend sets aside work and hands the plan back in one launch; replacing the redone slice in order keeps earlier slices done and live
topic t85; printf 's1\ns2\n' > "$TP/plan/order"; cp "$TP/plan/slices/s1.md" "$TP/plan/slices/s2.md"; signed
reviewer "turn() { case \$(basename \"\$DIR\") in s1-reviewer-1|s2-reviewer-[12]) $(finding 1 blocking) $(finding 2 note) result status=done verdict=findings finding.1=blocking finding.2=note ;; *) result status=done verdict=conforms ;; esac; end_turn; }"
run bash "$CONDUCTOR" "$TP"; bash "$LAUNCH" rule "$TP" --accept --text "old s2 accept" > /dev/null; answered
run bash "$CONDUCTOR" "$TP"; expect "t85 completes s1 and s2" 0
S1_TIP=$(awk -F'\t' '$2 == "slice_done" && $3 == "s1" { print $4 }' "$TP/delivery/ledger.tsv"); OLD85=$(git -C "$CO" rev-parse HEAD); N85=$(ls -d "$TP"/delivery/sessions/*/ | wc -l)
run bash "$LAUNCH" amend "$TP" --text "wrong order"; run bash "$LAUNCH" redo "$TP" --from s2 --text "refused"; rc_rev=$RC
rm -f "$TP/delivery/amend"
run bash "$LAUNCH" redo "$TP" --from s2 --text "drop s2"; rc_r85=$RC
run bash "$LAUNCH" amend "$TP" --text "replace s2 with s2a"; rc_a85=$RC
run bash "$CONDUCTOR" "$TP"
is "amend-before-redo is refused, while redo-before-amend sets aside s2 and writes plan.amend in one launch with no new session" \
  "$rc_rev $rc_r85 $rc_a85 $RC $(kvf "$TP/delivery/park" reason) $(git -C "$CO" rev-parse HEAD) $(git -C "$CO" for-each-ref --format='%(objectname)' refs/set-aside) $(sed -n 's/^done: //p' "$TP/plan.amend") [$(sed -n 's/^open: //p' "$TP/plan.amend")] $(ls -d "$TP"/delivery/sessions/*/ | wc -l)" \
  "1 0 0 20 plan_amend $S1_TIP $OLD85 s1 [] $N85"
printf 's1\ns2a\n' > "$TP/plan/order"; mv "$TP/plan/slices/s2.md" "$TP/plan/slices/s2a.md"; rm "$TP/plan.amend"; signed; answered
run bash "$CONDUCTOR" "$TP"; expect "amending order to replace s2 with s2a completes cleanly" 0
S85=$(bash "$LAUNCH" status "$TP" --slices); L85=$(bash "$LAUNCH" status "$TP" --land)
is "s1 stays done without re-running while old s2 records stay gone after s2 leaves plan/order" \
  "$(session_dirs s1 implementer) $(session_dirs s2a implementer) $(awk '$1 == "s1" || $1 == "s2a" { printf "%s:%s:%s ", $1, $2, $3 }' <<< "$S85")$(grep -c 's1-reviewer-1/findings/2\.md' <<< "$L85") $(grep -c 's2-reviewer-[12]/findings/2\.md' <<< "$L85") $(grep -c 's2\.1\.md' <<< "$L85")" \
  "1 1 s1:done:2/1 s2a:done:1/1 1 0 0"

fi; section_end
if section align; then
echo "aligning with the target"
# an implementer that, while it works, sees the target move (meanwhile: a command run in the product
# repository's main checkout); in a landing session it rebases, and resolves a conflict by keeping both
aligning() { # <what happens on the target meanwhile>
  implementer "turn() { case \$(basename \"\$DIR\") in
      land-*) git rebase -q main > /dev/null 2>&1 || { printf 'one\\nTWO\\nx\\n' > a.txt; git add a.txt; GIT_EDITOR=true git rebase --continue > /dev/null 2>&1; } ;;
      *) printf 'x\\n' >> a.txt; git commit -q -am 'add a line'; ( cd '$T/'\$(basename \"\$(dirname \"\$(dirname \"\$(dirname \"\$DIR\")\")\")\")'-repo' && $1 ) ;;
    esac; result status=done; end_turn; }"
}
meanwhile_beside='printf "b\\n" > b.txt && git add b.txt && git commit -q -m beside'
landed_on_main() { git -C "$T/$1-repo" merge-base --is-ancestor "$(git -C "$T/$1-repo" rev-parse main)" "$(git -C "$CO" rev-parse HEAD)"; }
topic t35; aligning "$meanwhile_beside"
run bash "$CONDUCTOR" "$TP"; expect "a target that moved during the slices" 0
is "has the topic rebased onto it before the final gates, and nothing reviewed again" \
  "$(landed_on_main t35 && echo on-main) $(kinds | tr ' ' '\n' | grep -c '^review$') $(kinds | grep -o 'rebase_begin rebase_end final_gate')" "on-main 1 rebase_begin rebase_end final_gate"
topic t36; aligning "$against"
run bash "$REAL_CONDUCTOR" "$TP"; expect "a rebase that meets a conflict" 0
is "goes to a rebase session, whose work a reviewer reads" "$(landed_on_main t36 && echo on-main) $(ls "$TP/delivery/sessions" | grep -c '^land-implementer-1$') $(awk -F'\t' '$2 == "review" && $3 == "land"' "$TP/delivery/ledger.tsv" | grep -c .)" "on-main 1 1"
is "and the topic's commits stay as they were made" "$(git -C "$CO" log --format=%s main..HEAD)" "add a line"
is "and the rebase session and its reviewer's ended" "$(tmux -L "$SOCK" ls 2>/dev/null | grep -c '^t36-land-')" "0"
topic t38; aligning ":"; run bash "$CONDUCTOR" "$TP"; ( cd "$T/t38-repo" && eval "$against" ); : > "$TP/delivery/approved"
run bash "$CONDUCTOR" "$TP"; expect "one that meets a conflict after the approval" 0
is "goes back to the owner for approval, the landing not done" "$(kinds | grep -c landed) $([ -e "$TP/delivery/approved" ] && echo approved) $(tail -1 "$TP/delivery/ledger.tsv" | cut -f2)" "0  await_approval"

upstream() { # <topic>: the product repository's main follows a bare remote, which a commit from elsewhere moves ahead
  git init -q --bare "$T/$1-remote.git"; git -C "$T/$1-repo" remote add origin "$T/$1-remote.git"
  git -C "$T/$1-repo" push -q origin main 2> /dev/null; git -C "$T/$1-repo" branch -q --set-upstream-to=origin/main main
  git clone -q -b main "$T/$1-remote.git" "$T/$1-other" 2> /dev/null
  ( cd "$T/$1-other" && printf 'b\n' > b.txt && git add b.txt && git commit -q -m "from elsewhere" && git push -q origin main 2> /dev/null )
}
topic t52; upstream t52
run bash "$CONDUCTOR" "$TP"; expect "an upstream ahead of the target" 0
is "is what the topic is aligned with, read from the remote" \
  "$(git -C "$CO" log --format=%s -1 "$(git -C "$CO" merge-base HEAD origin/main)") $(tail -1 "$TP/delivery/ledger.tsv" | tr '\t' '\n' | sed -n 's/^remote=//p')" "from elsewhere read"
( cd "$T/t52-repo" && printf 'c\n' > c.txt && git add c.txt && git commit -q -m 'later local' )
base=$(git -C "$CO" rev-parse origin/main); head=$(git -C "$CO" rev-parse HEAD)
run bash "$LAUNCH" status "$TP" --land
is "the approval report keeps its recorded base and topic range" \
  "$(grep -c "$base" <<< "$OUT") $(grep -c 'from elsewhere' <<< "$OUT") $(grep -c 'add line 1' <<< "$OUT") $(grep -c 'later local' <<< "$OUT") $(tail -1 "$TP/delivery/ledger.tsv" | grep -c "head=$head")" "1 0 1 0 1"
topic t53; upstream t53; ( cd "$T/t53-repo" && printf 'c\n' > c.txt && git add c.txt && git commit -q -m "here" )
run bash "$CONDUCTOR" "$TP"; expect "a target that diverged from its upstream" 20
is "is the owner's to put in order" "$(kvf "$TP/delivery/park" reason) $(kinds | grep -c await_approval)" "target_diverged 0"
reworder() { topic "$1"; implementer "turn() { case \$(basename \"\$DIR\") in
    land-*) [ \"\$1\" != 1 ] || { git rebase -q main > /dev/null 2>&1 || { printf 'one\\nTWO\\nx\\n' > a.txt; git add a.txt; GIT_EDITOR=true git rebase --continue > /dev/null 2>&1; }; }
            git commit -q --amend -m \"\$([ \"\$1\" = 1 ] && echo reworded || echo 'add a line')\" ;;
    *) printf 'x\\n' >> a.txt; git commit -q -am 'add a line'; ( cd '$T/$1-repo' && $against ) ;;
  esac; result status=done; end_turn; }"; }
reworder t39
run bash "$CONDUCTOR" "$TP"; expect "a rebase session that rewrites the topic's commits" 20
is "is stopped for the owner before anything lands" "$(kvf "$TP/delivery/park" reason)" "land_conflict"
signed; run bash "$HERE/launch.sh" launch "$TP" --in-place; expect "and launched again without the owner's ruling, refused" 1
rule_ok; run bash "$CONDUCTOR" "$TP"
is "his plain ruling goes to the rebase session, which puts the subject back; nothing is adopted" "$RC $(git -C "$CO" log -1 --format=%s) $(kinds | grep -c adopt) $(tail -1 "$TP/delivery/ledger.tsv" | cut -f2)" "0 add a line 0 await_approval"
reworder t109; run bash "$CONDUCTOR" "$TP"; run bash "$LAUNCH" rule "$TP" --accept --text "keep it as it is"; answered; run bash "$CONDUCTOR" "$TP"
is "or, with --accept, the rebase ends as the session left it, nothing sent to it" "$RC $(git -C "$CO" log -1 --format=%s) $(grep -c 'input=ruled' "$TP/delivery/ledger.tsv") $(tail -1 "$TP/delivery/ledger.tsv" | cut -f2)" "0 reworded 0 await_approval"
reworder t110; run bash "$CONDUCTOR" "$TP"; git -C "$CO" commit -q --allow-empty -m outside; run bash "$LAUNCH" rule "$TP" --accept --text "keep it as it is"; answered; run bash "$CONDUCTOR" "$TP"
is "but a branch moved from outside since is adopted as such, not taken as the session's" "$RC $(git -C "$CO" log -1 --format=%s) $(kinds | tr ' ' '\n' | grep -c '^adopt$') $(tail -1 "$TP/delivery/ledger.tsv" | cut -f2)" "0 outside 1 await_approval"
topic t40; subst "s#^gate.final.lines=.*#gate.final.lines=git -C '$T/t40-repo' commit -q --allow-empty -m busy#" "$TP/topic.kv" "$TP/delivery/topic.kv"
run bash "$CONDUCTOR" "$TP"; : > "$TP/delivery/approved"
run bash "$CONDUCTOR" "$TP"; expect "a target that keeps moving while the topic lands" 0
is "is aligned with twice, then the owner is asked again" "$(kinds | grep -c landed) $(tail -1 "$TP/delivery/ledger.tsv" | cut -f2) $(kinds | tr ' ' '\n' | grep -c '^rebase_end$')" "0 await_approval 2"

topic t57; aligning "$against"
reviewer "turn() { case \$(basename \"\$DIR\") in land-*) $(finding 1 blocking) result status=done verdict=findings finding.1=blocking ;; *) result status=done verdict=conforms ;; esac; end_turn; }"
run bash "$CONDUCTOR" "$TP"; expect "a rebase whose review still blocks the second time" 20
is "parks for the owner" "$(kvf "$TP/delivery/park" reason)" "rebase_findings"
run bash "$LAUNCH" rule "$TP" --accept --text "so be it"; expect "who accepts it with --accept" 0
answered; run bash "$CONDUCTOR" "$TP"; expect "the landing goes on as the rebase left the branch" 0
is "the rebase ended, the anchors read on the target, nothing adopted, nothing else asked of him" \
  "$(tail -1 "$TP/delivery/ledger.tsv" | cut -f2) $([ -e "$TP/delivery/land-anchors" ] && echo anchors) $(kinds | grep -c adopt) $(kinds | tr ' ' '\n' | grep -c '^park$')" "await_approval anchors 0 1"
run bash "$LAUNCH" status "$TP" --land
is "the accepted rebase findings are recorded and shown to the owner" \
  "$(awk -F'\t' '$2 == "accepted" { n++ } END { print n+0 }' "$TP/delivery/ledger.tsv") $(grep -c 'slice land: t' <<< "$OUT") $(grep -c 'accepted by land\.' <<< "$OUT")" "1 1 1"
topic t106; acting "$against"
mkdir -p "$TP/delivery/rulings"; printf 'park: p0\nscope: topic\n\nkeep topic rule\n' > "$TP/delivery/rulings/topic.1.md"
reviewer "turn() { case \$(basename \"\$DIR\") in land-reviewer-[12]) $(finding 1 blocking) result status=done verdict=findings finding.1=blocking ;; *) result status=done verdict=conforms ;; esac; end_turn; }"
run bash "$CONDUCTOR" "$TP"; rule_ok; run bash "$CONDUCTOR" "$TP"
is "a plain ruling on it is fixed as ruled, folded, and a fresh review judges again" \
  "$RC $(kinds | grep -c accepted) $(session_dirs land reviewer) $(grep -c 'rulings/land\.' "$TP/delivery/sessions/land-implementer-1.fix.land-reviewer-2") $(git -C "$CO" rev-list --count main..HEAD)" "0 0 3 1 1"
is "rebase implementer, review and rereview each receive active landing rulings" \
  "$(grep -c 'rulings/topic\.1\.md' "$TP/delivery/sessions/land-implementer-1/input.1.md") $(grep -c 'rulings/topic\.1\.md' "$TP/delivery/sessions/land-reviewer-1/input.1.md") $(grep -c 'rulings/land\.' "$TP/delivery/sessions/land-reviewer-3/input.1.md") $(grep -c 'rulings/topic\.1\.md' "$TP/delivery/sessions/land-reviewer-3/input.1.md")" "1 1 1 1"
topic t106b; acting "$against"
reviewer "turn() { case \$(basename \"\$DIR\") in land-*) $(finding 1 blocking) result status=done verdict=findings finding.1=blocking ;; *) result status=done verdict=conforms ;; esac; end_turn; }"
run bash "$CONDUCTOR" "$TP"; bash "$LAUNCH" rule "$TP" --text "try once" > /dev/null; answered; run bash "$CONDUCTOR" "$TP"
run bash "$LAUNCH" rule "$TP" --text "try twice"; rc_rb3=$RC
run bash "$LAUNCH" rule "$TP" --accept --text "keep rebase"; rc_rba=$RC; answered; run bash "$CONDUCTOR" "$TP"
is "a third blocking rebase review refuses plain rule and completes on rule --accept" \
  "$rc_rb3 $rc_rba $RC $(session_dirs land reviewer) $(tail -1 "$TP/delivery/ledger.tsv" | cut -f2)" "1 0 0 3 await_approval"
topic t58; implementer "turn() { case \$(basename \"\$DIR\") in
    land-*) printf 'which side?\\n' > \"\$DIR/question.md\"; result status=blocked ;;
    *) printf 'x\\n' >> a.txt; git commit -q -am 'add a line'; ( cd '$T/t58-repo' && $against ); result status=done ;;
  esac; end_turn; }"
run bash "$CONDUCTOR" "$TP"; expect "a rebase that needs the owner" 20
is "parks for him" "$(kvf "$TP/delivery/park" reason)" "land_conflict"
( cd "$CO" && { git rebase -q main > /dev/null 2>&1 || { printf 'one\nTWO\nx\n' > a.txt; git add a.txt; GIT_EDITOR=true git rebase --continue > /dev/null 2>&1; }; } )
rule_ok; run bash "$CONDUCTOR" "$TP"; expect "who rebases it himself and rules: the branch is adopted as it is" 0
is "and put to him for approval, nothing else asked of him" "$(kinds | grep -o adopt) $(tail -1 "$TP/delivery/ledger.tsv" | cut -f2) $(kinds | tr ' ' '\n' | grep -c '^park$')" "adopt await_approval 1"

land_order() { awk -F'\t' '($2 == "review" && $3 == "land") || $2 == "rebase_end" || $2 == "final_gate" || $2 == "await_approval" { printf "%s ", $2 }' "$TP/delivery/ledger.tsv"; }
land_fix_inputs() { awk -F'\t' '$2 == "session" && $3 == "land" && /\tinput=fix\t/ && /outcome=running/ { n++ } END { print n+0 }' "$TP/delivery/ledger.tsv"; }

NO_CHECKOUT=1 topic t90
git -C "$T/t90-repo" worktree add -q --detach "$T/t90-pin" main
bash "$ROOT/contract/anchor.sh" pin "$TP" product "$T/t90-pin" > /dev/null
bash "$ROOT/contract/anchor.sh" add "$TP" product a.txt 1 1 one > /dev/null
git -C "$T/t90-repo" worktree add -q -b t90 "$CO" main
implementer "turn() { printf 'x\\n' >> a.txt; git commit -q -am 'add a line'; ( cd '$T/t90-repo' && printf 'b\\n' > b.txt && git add b.txt && git commit -q -m beside ); mv '$T/t90-pin' '$T/t90-pin.gone'; result status=done; end_turn; }"
run bash "$CONDUCTOR" "$TP"; expect "an unreadable anchor at landing" 20
is "parks instead of requesting approval" "$(kvf "$TP/delivery/park" reason)" anchors_unreadable
is "and runs neither final gate nor approval" "$(awk -F'\t' '$2 == "final_gate" { f++ } $2 == "await_approval" { a++ } END { print f+0, a+0 }' "$TP/delivery/ledger.tsv")" "0 0"

second_rule() { reviewer "turn() { case \$(basename \"\$DIR\") in land-reviewer-1) $(finding 1 blocking) result status=done verdict=findings finding.1=blocking ;; land-reviewer-2) $(finding 2 rule) result status=done verdict=conforms finding.2=rule ;; *) result status=done verdict=conforms ;; esac; end_turn; }"; }
topic t86; aligning "$against"; second_rule
run bash "$CONDUCTOR" "$TP"; expect "a rule finding first seen by the second rebase review" 0
is "gets one fix of its own and no third review" "$(land_fix_inputs) $(session_dirs land reviewer)" "2 2"
is "and then finishes the rebase and final gates" "$(land_order)" "review review rebase_end final_gate await_approval "
run bash "$LAUNCH" status "$TP" --land
is "and lists the second-round rule fix as not reviewed again" "$(grep -c 'the landing, after land-reviewer-2' <<< "$OUT")" 1
is "the second reviewer is given the first review and what the fix changed; each fix is a row" \
  "$(grep -c 'land-reviewer-1/review.md' "$TP/delivery/sessions/land-reviewer-2/input.1.md") $(awk -F'\t' '$2 == "fix" && $3 == "land"' "$TP/delivery/ledger.tsv" | grep -o 'blocking=[a-z]*' | tr '\n' ' ')" "1 blocking=yes blocking=no "

NO_CHECKOUT=1 topic t93
git -C "$T/t93-repo" worktree add -q --detach "$T/t93-pin" main
bash "$ROOT/contract/anchor.sh" pin "$TP" product "$T/t93-pin" > /dev/null
bash "$ROOT/contract/anchor.sh" add "$TP" product a.txt 1 1 one > /dev/null
git -C "$T/t93-repo" worktree add -q -b t93 "$CO" main; own_pin t93
implementer "turn() { printf 'x\\n' >> a.txt; git commit -q -am 'add a line'; ( cd '$T/t93-repo' && printf 'ONE\\ntwo\\n' > a.txt && git commit -q -am against ); mv '$T/t93-pin' '$T/t93-pin.gone'; result status=done; end_turn; }"
run bash "$CONDUCTOR" "$TP"; expect "a landing anchor failure first parks" 20
mv "$T/t93-pin.gone" "$T/t93-pin"; answered
run bash "$CONDUCTOR" "$TP"; expect "restoring the pin retries the anchor reading" 0
is "and records the changed anchor this time" "$(grep -c 'a1 changed' "$TP/delivery/land-anchors")" 1
is "and not the anchor of the topic branch's own pin, which the target does not have" "$(grep -c a2 "$TP/delivery/land-anchors")" 0
run bash "$LAUNCH" status "$TP" --land
is "so the owner sees the changed-anchor section" "$(grep -c 'code the plan rests on that changed' <<< "$OUT")" 1

topic t95; two_commits
implementer 'turn() { if [ "$1" = 1 ]; then printf "x\n" >> a.txt; git commit -q -am "add a line"; result status=done; else printf "which scope?\n" > "$DIR/question.md"; result status=blocked; fi; end_turn; }'
run bash "$CONDUCTOR" "$TP"
is "a count continuation that needs the owner parks" "$RC $(kvf "$TP/delivery/park" reason) $([ -s "$TP/delivery/sessions/s1-implementer-1/question.md" ] && echo yes) $(kinds | grep -c slice_done) $(kinds | grep -c await_approval)" "20 blocked yes 0 0"
topic t97; two_commits
implementer 'turn() { if [ "$1" = 1 ]; then printf "x\n" >> a.txt; git commit -q -am "add a line"; result status=done; else printf "the count cannot hold\n" > "$DIR/amend.md"; result status=plan_amend; fi; end_turn; }'
run bash "$CONDUCTOR" "$TP"
is "a count continuation can hand the plan back" "$RC $(kvf "$TP/delivery/park" reason) $(hdr_cause "$TP/plan.amend") $(kinds | grep -c slice_done) $(kinds | grep -c await_approval)" "20 plan_amend implementer 0 0"

topic t96
implementer "turn() { case \$(basename \"\$DIR\") in
  land-*) if [ \"\$1\" = 1 ]; then git rebase -q main > /dev/null 2>&1 || { printf 'one\\nTWO\\nx\\n' > a.txt; git add a.txt; GIT_EDITOR=true git rebase --continue > /dev/null 2>&1; }; result status=done;
          elif [ \"\$1\" = 2 ]; then printf 'fixed\\n' >> a.txt; git add a.txt; git commit -q --amend --no-edit; result status=done;
          elif [ \"\$1\" = 3 ]; then printf 'which side now?\\n' > \"\$DIR/question.md\"; result status=blocked; else result status=done; fi ;;
  *) printf 'x\\n' >> a.txt; git commit -q -am 'add a line'; ( cd '$T/t96-repo' && printf 'one\\nTWO\\n' > a.txt && git commit -q -am against ); result status=done ;;
esac; end_turn; }"
reviewer "turn() { case \$(basename \"\$DIR\") in land-reviewer-1) $(finding 1 blocking) result status=done verdict=findings finding.1=blocking ;; land-reviewer-2) $(finding 2 rule) result status=done verdict=conforms finding.2=rule ;; *) result status=done verdict=conforms ;; esac; end_turn; }"
run bash "$CONDUCTOR" "$TP"
is "a blocked second rebase fix asks the owner" "$RC $(kvf "$TP/delivery/park" reason) $([ -s "$TP/delivery/sessions/land-implementer-1/question.md" ] && echo yes)" "20 land_conflict yes"
is "and records no fix of that review, no rebase end and no approval" "$(grep -c 'after=land-reviewer-2' "$TP/delivery/ledger.tsv") $(kinds | tr ' ' '\n' | grep -cE '^(rebase_end|await_approval)$')" "0 0"
rule_ok; run bash "$CONDUCTOR" "$TP"
is "his plain ruling goes to the rebase session, and the landing goes on" "$RC $(grep -c 'input=ruled' "$TP/delivery/ledger.tsv") $(tail -1 "$TP/delivery/ledger.tsv" | cut -f2)" "0 1 await_approval"

topic t98
reviewer "turn() { if [ \"\$(basename \"\$DIR\")\" = s1-reviewer-1 ]; then $(finding 1 blocking) result status=done verdict=findings finding.1=blocking; else result status=done verdict=conforms; fi; end_turn; }"
implementer 'turn() { [ "$1" = 1 ] || sleep 10; printf "x\n" >> a.txt; git commit -q -am "add line $1"; result status=done; end_turn; }'
kill_during "$TP/delivery/sessions/s1-implementer-1/input.2.md" dies
run bash "$CONDUCTOR" "$TP"; expect "a fix found failed by wait is retried with its original input" 0
is "keeps op on the failed wait and uses one replacement" "$(awk -F'\t' '$2 == "session" && /how=wait/ && /outcome=failed/ && /op=fix:/ { n++ } END { print n+0 }' "$TP/delivery/ledger.tsv") $(session_dirs s1 implementer) $(kinds | grep -c slice_done)" "1 2 1"

topic t103
reviewer "turn() { if [ \"\$(basename \"\$DIR\")\" = s1-reviewer-1 ]; then $(finding 1 blocking) result status=done verdict=findings finding.1=blocking; else result status=done verdict=conforms; fi; end_turn; }"
implementer 'turn() { case $(basename "$DIR") in
  s1-implementer-1) if [ "$1" = 1 ]; then printf "x\n" >> a.txt; git commit -q -am "add a line"; result status=done; else quit; fi ;;
  s1-implementer-2|s1-implementer-3|s1-implementer-4) quit ;;
  *) result status=done ;;
esac; end_turn; }'
run bash "$CONDUCTOR" "$TP"; expect "the original failed continuation parks" 20
run bash "$CONDUCTOR" "$TP"; expect "three failed replacements park as sessions_failed" 20
is "those attempts used the original input" "$(session_dirs s1 implementer)" 4
run bash "$CONDUCTOR" "$TP"; expect "the next recovery finds the original sidecar across fresh generations" 0
is "uses one new replacement and completes" "$(session_dirs s1 implementer) $(kinds | grep -c slice_done)" "5 1"
is "and still gives it the review finding" "$(grep -c 's1-reviewer-1/findings/1.md' "$TP/delivery/sessions/s1-implementer-5/input.1.md")" 1
is "rewriting output paths from the original session across generations without leaking into the next reviewer" \
  "$(grep -cE 's1-implementer-1/(notes|question|amend)\.md' "$TP/delivery/sessions/s1-implementer-5/input.1.md") $(grep -c 's1-implementer-5/notes\.md' "$TP/delivery/sessions/s1-implementer-5/input.1.md") $(grep -c 's1-implementer-5/question\.md' "$TP/delivery/sessions/s1-implementer-5/input.1.md") $(grep -c 's1-implementer-1/notes\.md' "$TP/delivery/sessions/s1-implementer-1.fix.s1-reviewer-1") $(grep -c 'Deal with every finding' "$TP/delivery/sessions/s1-reviewer-2/input.1.md")" \
  "0 2 2 1 0"

fi; section_end
if section adopt; then
echo "a branch changed from outside"
rule_park() { mkdir -p "$TP/delivery/rulings"; printf 'park: %s\nscope: slice\n\nadopt it\n' "$(kvf "$TP/delivery/park" id)" > "$TP/delivery/rulings/topic.$RANDOM.md"; answered; }
topic t41; run bash "$CONDUCTOR" "$TP"; git -C "$CO" commit -q --allow-empty -m "the owner's touch"; : > "$TP/delivery/approved"
run bash "$CONDUCTOR" "$TP"; expect "a commit made on the topic branch from outside" 20
is "parks the topic rather than land what nobody checked" "$(kvf "$TP/delivery/park" reason) $(kinds | grep -c landed)" "branch_moved 0"
rule_park; run bash "$CONDUCTOR" "$TP"; expect "the owner rules to adopt it" 0
is "it is adopted, gated, and put to him again" "$(kinds | grep -o 'adopt final_gate await_approval') $([ -e "$TP/delivery/approved" ] && echo approved)" "adopt final_gate await_approval "
a=$(awk -F'\t' '$2 == "adopt"' "$TP/delivery/ledger.tsv" | tr '\t' '\n' | sed -n 's/^added=\(.*\),$/\1/p'); is "its row naming the commit he added by its id" "$a" "$(git -C "$CO" rev-parse --short="${#a}" HEAD)"
run bash "$LAUNCH" status "$TP" --land; is "and what he reads before approving lists it" "$(grep -c "^  added: $a" <<< "$OUT")" "1"
: > "$TP/delivery/approved"; run bash "$CONDUCTOR" "$TP"
is "and lands with it" "$(git -C "$T/t41-repo" log --format=%s -1 main)" "the owner's touch"
topic t42; run bash "$CONDUCTOR" "$TP"; git -C "$CO" reset -q --hard main; git -C "$CO" commit -q --allow-empty -m other; : > "$TP/delivery/approved"
run bash "$CONDUCTOR" "$TP"; rule_park; run bash "$CONDUCTOR" "$TP"; expect "a branch rewritten without the commits the ledger recorded" 20
is "cannot be adopted" "$(kvf "$TP/delivery/park" reason)" "adopt_mismatch"
topic t42b; run bash "$CONDUCTOR" "$TP"
git -C "$CO" checkout -q --orphan t42b-orphan; git -C "$CO" commit -q --allow-empty -m unrelated; git -C "$CO" checkout -q -B t42b
run bash "$CONDUCTOR" "$TP"; expect "a branch with no common history with the target" 20
is "parks adopt_mismatch rather than adopting an empty diff" "$(kvf "$TP/delivery/park" reason) $(kinds | grep -c adopt)" "adopt_mismatch 0"
topic t43; run bash "$CONDUCTOR" "$TP"; : > "$CO/a.txt"; git -C "$CO" commit -q -am "empty it"
run bash "$CONDUCTOR" "$TP"; rule_park; run bash "$CONDUCTOR" "$TP"; expect "an adopted branch on which a slice gate is red" 20
is "parks for that" "$(kvf "$TP/delivery/park" reason)" "gates_red_after_adopt"

topic t59; run bash "$CONDUCTOR" "$TP"; git -C "$CO" commit -q --allow-empty -m "the owner's touch"; : > "$TP/delivery/approved"
run bash "$CONDUCTOR" "$TP"; rule_park; run bash "$CONDUCTOR" "$TP"
git -C "$CO" commit -q --allow-empty -m "and another"; : > "$TP/delivery/approved"
run bash "$CONDUCTOR" "$TP"; expect "a second change from outside, after one was adopted" 20
is "parks the topic again: a ruling adopts once" "$(kvf "$TP/delivery/park" reason) $(kinds | grep -c landed)" "branch_moved 0"

NO_CHECKOUT=1 topic t91
git -C "$T/t91-repo" worktree add -q --detach "$T/t91-pin" main
bash "$ROOT/contract/anchor.sh" pin "$TP" product "$T/t91-pin" > /dev/null
bash "$ROOT/contract/anchor.sh" add "$TP" product a.txt 1 1 one > /dev/null
git -C "$T/t91-repo" worktree add -q -b t91 "$CO" main; own_pin t91
run bash "$CONDUCTOR" "$TP"; expect "a topic with anchors first reaches approval" 0
( cd "$T/t91-repo" && printf 'b\n' > b.txt && git add b.txt && git commit -q -m beside )
git -C "$CO" rebase -q main
run bash "$CONDUCTOR" "$TP"; expect "the owner is asked about the moved branch" 20
rule_park; mv "$T/t91-pin" "$T/t91-pin.gone"
run bash "$CONDUCTOR" "$TP"; expect "an unreadable anchor while adopting a new base" 20
is "is a tool fault, not a plan amendment" "$(kvf "$TP/delivery/park" reason)" anchors_unreadable
is "and does not record adoption" "$(kinds | grep -c adopt)" 0
mv "$T/t91-pin.gone" "$T/t91-pin"; answered; run bash "$CONDUCTOR" "$TP"; rule_park; run bash "$CONDUCTOR" "$TP"
is "with the pin back it is adopted: the new base has no region of the topic branch's own pin, and the plan is not handed back for that" \
  "$RC $(kinds | tr ' ' '\n' | grep -c '^adopt$')$([ -e "$TP/plan.amend" ] && echo ' amend')" "0 1"

fi; section_end
if section landing; then
echo "the landing"
topic t17; setkv 'commit.subject_regex=.'; subst 's/^gate.final.lines=.*/gate.final.lines=false/' "$TP/topic.kv" "$TP/delivery/topic.kv"
run bash "$CONDUCTOR" "$TP"; is "a final gate red on the topic's last commit, and red again once repaired, hands the plan back and asks for no approval" "$RC $(kvf "$TP/delivery/park" reason) $(hdr_cause "$TP/plan.amend") $(kinds | grep -c await_approval) $(finals)" "20 plan_amend final_gate 0 red repaired red "
is "final repair receives commit rules and prior notes path" "$(grep -cF 'commit.subject_regex=.' "$TP/delivery/sessions/land-implementer-1/input.1.md") $(grep -cF "$TP/delivery/notes.md" "$TP/delivery/sessions/land-implementer-1/input.1.md")" "1 1"
topic t119; subst 's/^gate.final.lines=.*/gate.final.lines=test -e built/' "$TP/topic.kv" "$TP/delivery/topic.kv"
implementer "turn() { case \$DIR in */land-*) : > built; bash \"\$RUNNER/../delivery-workflow/gate.sh\" \"\$DIR/../../..\" final \"\$PWD\" main > /dev/null ;;
    *) echo built > .gitignore; echo x >> a.txt; git add .gitignore; git commit -q -am x ;; esac; result status=done; end_turn; }"
run bash "$CONDUCTOR" "$TP"; is "a final gate its repair passed in the topic checkout, on a file git ignores there, runs again on the commit alone: red, the plan goes back" "$RC $(kvf "$TP/delivery/park" reason) $(hdr_cause "$TP/plan.amend") $(finals)" "20 plan_amend final_gate red repaired red "
topic t120; git -C "$T/t120-repo" worktree add -q --detach "$T/t120-repo-t120-check" main; : > "$T/t120-repo-t120-check/left"; run bash "$CONDUCTOR" "$TP"
is "a temporary checkout that a conductor stopped in the middle of its gates left is taken over" "$RC $(tail -1 "$TP/delivery/ledger.tsv" | cut -f2)" "0 await_approval"
topic t110; subst 's/^gate.final.lines=.*/gate.final.lines=grep -qx fixed a.txt/' "$TP/topic.kv" "$TP/delivery/topic.kv"
implementer "turn() { if grep -qx fixed a.txt; then printf 'one\\nTWO\\nx\\nfixed\\n' > a.txt; git commit -q --amend -am mend; elif ! grep -qx x a.txt; then printf 'x\\n' >> a.txt; git commit -q -am x; ( cd '$T/t110-repo' && $against )
  elif ! git merge-base --is-ancestor main HEAD; then git rebase -q main > /dev/null 2>&1 || { printf 'one\\nTWO\\nx\\n' > a.txt; git add a.txt; GIT_EDITOR=true git rebase --continue > /dev/null 2>&1; }
  else printf 'fixed\\n' > a.txt; git commit -q -am mend; fi; result status=done; end_turn; }"; run bash "$CONDUCTOR" "$TP"
is "a final gate red after a conflicted rebase is repaired once in a commit of its own, reviewed, and put to the owner" "$RC $(finals)$(reviews)$(tail -1 "$TP/delivery/ledger.tsv" | cut -f2)" "0 red repaired green conforms conforms conforms await_approval"
is "that commit, red on a slice gate, went back to its implementer under the slice's repair rule first" "$(grep -c $'\tland\t.*\tinput=repair\t' "$TP/delivery/ledger.tsv") $(green_on "$(git -C "$CO" rev-parse HEAD)")" "1 1"
topic t112; subst "s#^gate.final.lines=.*#gate.final.lines=test -e '$T/t112-ok'#" "$TP/topic.kv" "$TP/delivery/topic.kv"
implementer "turn() { case \$DIR in */land-*) [ -e '$T/t112-ok' ] || { : > '$T/t112-ok'; echo 'the service the gate needs was down' > \"\$DIR/notes.md\"; }
    if [ -e stray ]; then rm stray; elif git diff --quiet; then echo y >> a.txt; else git checkout -q a.txt; : > stray; fi ;; *) echo x >> a.txt; git commit -q -am x ;; esac; result status=done; end_turn; }"
run bash "$CONDUCTOR" "$TP"; is "a repair that makes no commit but leaves a changed file, then an untracked one, has each sent back to its implementer before the gates run again" "$RC $(finals)$(grep -c $'\tland\t.*\tinput=repair\t' "$TP/delivery/ledger.tsv") $(tail -1 "$TP/delivery/ledger.tsv" | cut -f2)" "0 red repaired green 2 await_approval"
run bash "$LAUNCH" status "$TP" --land; is "and what its implementer found is published to notes.md and cited by path and line count in the report" \
  "$(grep -c 'the gate needs was down' "$TP/delivery/notes.md") $(grep -cF "  $TP/delivery/notes.md ($(awk 'END { print NR }' "$TP/delivery/notes.md") lines)" <<< "$OUT") $(grep -c 'the gate needs was down' <<< "$OUT")" "1 1 0"
# the report's lines: its heading for the section, the section's own, any other section's
topic t117; run bash "$CONDUCTOR" "$TP"; left() { run bash "$LAUNCH" status "$TP" --land; printf '%s%s%s ' "$(grep -c 'leaves to the owner' <<< "$OUT")" "$(grep -c -e 'no case lost' -e 'three versions' <<< "$OUT")" "$(grep -c -e 'in: counting' -e '^ *count$' <<< "$OUT")"; }
none=$(left); printf '## Core need\n\ncount\n\n## Before landing\n\nrun elsewhere: no case lost\n\n### how\n\nthree versions\n\n## Scope\n\nin: counting\n' > "$TP/plan/context.md"; mid=$(left)
printf '## Core need\n\ncount\n\n## Scope\n\nin: counting\n\n## Before landing \n\nrun elsewhere: no case lost\n' > "$TP/plan/context.md"
is "what the plan leaves to the owner before landing is in his report: that section whole, wherever it stands, no other, and nothing when the plan has none" "$none$mid$(left)" "000 120 110 "
mending='turn() { case $(basename "$DIR"):$(cat "${2#Read and execute }") in s1-*) grep -qx built a.txt || { echo built >> a.txt; git commit -q -am build; } ;;
  *findings/*) grep -qx fixed a.txt || { echo fixed >> a.txt; git commit -q -am fix; } ;; *rulings/land.*) grep -qx mended a.txt || { echo mended >> a.txt; git commit -q -am mend; } ;;
  *) echo which > "$DIR/question.md"; result status=blocked; end_turn; return ;; esac; result status=done; end_turn; }'
RCS=" 0 20" END=park stops "a final gate red after the approval, its repair asking the owner, from the red on" c8 '$2 == "final_gate" && /result=red/' "" 'topic c8; judging conforms always; implementer "$mending"' C ': > "$TP/delivery/approved"; setkv "gate.final.mend=grep -qx mended a.txt"' C
rule_ok; run bash "$CONDUCTOR" "$TP"; bash "$LAUNCH" rule "$TP" --accept --text "so be it" > /dev/null; answered; run bash "$CONDUCTOR" "$TP"
is "ruled on, then reviewed twice blocking and accepted, the repair is put to the owner: the final kind's prompts, keys and parks" "$RC $(awk -F'\t' '$2 == "final_gate" || ($3 == "land" && ($2 == "park" || /\toutcome=running$/)) { for (i = 6; i <= NF; i++) if ($i ~ /^(input|op|reason|result)=/) printf "%s ", substr($i, index($i, "=") + 1) }' "$TP/delivery/ledger.tsv")$(grep -c "final gates' repair" "$TP/delivery/sessions/land-implementer-1.fix.land-reviewer-1") $(tail -1 "$TP/delivery/ledger.tsv" | cut -f2)" \
  "0 green red final final blocked ruled ruled:land.1.md review review:0.1 fix fix:land-reviewer-1 rereview review:0.2 review_findings repaired green 1 await_approval"

topic t54; run bash "$CONDUCTOR" "$TP"; C54=$(git -C "$T/t54-repo" rev-parse main); git -C "$T/t54-repo" checkout -q -b elsewhere; : > "$TP/delivery/approved"
run bash "$CONDUCTOR" "$TP"; expect "a target no checkout has checked out" 0
is "is moved itself, fast-forward, the branch checked out left where it was" "$(git -C "$T/t54-repo" log --format=%s -1 main) $(git -C "$T/t54-repo" rev-parse elsewhere)" "add line 1 $C54"
topic t118; run bash "$CONDUCTOR" "$TP"; C118=$(git -C "$T/t118-repo" rev-parse main); : > "$TP/delivery/approved"; printf 'more\n' >> "$TP/plan/context.md"
run bash "$CONDUCTOR" "$TP"; is "an approval given before the plan changed lands nothing: it is withdrawn and the owner asked anew" \
  "$RC $(kinds | grep -c landed) $(git -C "$T/t118-repo" rev-parse main) $([ -e "$TP/delivery/approved" ] && echo approved)$(tail -1 "$TP/delivery/ledger.tsv" | cut -f2)" "0 0 $C118 await_approval"
topic t55; run bash "$CONDUCTOR" "$TP"; C55=$(git -C "$T/t55-repo" rev-parse main); printf 'mine\n' >> "$T/t55-repo/a.txt"; : > "$TP/delivery/approved"
run bash "$CONDUCTOR" "$TP"; expect "a change of the owner's in the target's checkout that the landing would overwrite" 20
is "is left alone, and nothing lands" "$(kvf "$TP/delivery/park" reason) $(tail -1 "$T/t55-repo/a.txt") $(git -C "$T/t55-repo" rev-parse main)" "land_refused mine $C55"
topic t56; run bash "$CONDUCTOR" "$TP"; : > "$CO/notes-of-mine"; : > "$TP/delivery/approved"
run bash "$CONDUCTOR" "$TP"; expect "a topic checkout holding a file of the owner's lands" 0
is "and is kept, file and all, and said so" "$([ -e "$CO/notes-of-mine" ] && echo kept) $(awk -F'\t' '$2 == "cleanup"' "$TP/delivery/ledger.tsv" | grep -c "kept=$CO")" "kept 1"
# five pins: two review checkouts as they were made, one of them holding a file; one a commit was made in; one somebody works in on a
# branch; one of another repository. Two refs set aside that are not this topic's: another branch's, and one of a branch named under its own
topic t116; R="$T/t116-repo"; P=$(git -C "$R" rev-parse main); for w in rev file moved; do git -C "$R" worktree add -q --detach "$R-$w" main; done
git -C "$R" worktree add -q -b work "$R-work" main; : > "$R-file/evidence"; git -C "$R-moved" commit -q --allow-empty -m tried
for w in rev file moved work; do printf '%s\t%s\t%s\n' "$w" "$R-$w" "$P"; done > "$TP/plan/pins"
git init -q "$T/t116-far" && git -C "$T/t116-far" commit -q --allow-empty -m far && git -C "$T/t116-far" worktree add -q --detach "$R-far"
printf 'far\t%s\t%s\n' "$R-far" "$(git -C "$T/t116-far" rev-parse HEAD)" >> "$TP/plan/pins"
git -C "$T/t116-far" worktree add -q --detach "$T/t116-own"; printf 'path=%s\ncommit=%s\n' "$T/t116-own" "$(git -C "$T/t116-far" rev-parse HEAD)" > "$TP/delivery/workflow"
run bash "$CONDUCTOR" "$TP"; bash "$LAUNCH" redo "$TP" --from s1 --text again > /dev/null; run bash "$CONDUCTOR" "$TP"
git -C "$R" update-ref refs/set-aside/other/1.0 "$P"; git -C "$R" update-ref refs/set-aside/t116/sub/1.0 "$P"; : > "$TP/delivery/approved"; run bash "$CONDUCTOR" "$TP"
is "a landing removes the plan's review checkouts still detached at their pins, in whichever repository, git's refusal kept and said, and what this topic's redo set aside, no other branch's" \
  "$RC $(for w in rev file moved work far; do [ ! -e "$R-$w" ] || printf '%s ' "$w"; done)$(awk -F'\t' '$2 == "cleanup"' "$TP/delivery/ledger.tsv" | tr '\t' '\n' | sed -n 's/^kept=//p') $(git -C "$R" for-each-ref --format='%(refname)' refs/set-aside | tr '\n' ' ')" \
  "0 file moved work $R-file refs/set-aside/other/1.0 refs/set-aside/t116/sub/1.0 "
is "and leaves the topic's own checkout of the workflow, which the topic is still read from" "$([ -e "$T/t116-own" ] && echo there)" there

fi; section_end
if section launch; then
echo "launch.sh"
NO_CHECKOUT=1 topic l1; signed; BASEL=$(git -C "${CO%-l1}" rev-parse main 2>/dev/null || git -C "$T/l1-repo" rev-parse main)
run bash "$LAUNCH" launch "$TP" --in-place; expect "launch starts the topic and returns" 0
until_status AWAITING_APPROVAL 60; is "the conductor runs it up to the owner's approval" "$(bash "$LAUNCH" status "$TP" | head -1)" "state=AWAITING_APPROVAL"
is "on a checkout of its own branch, made from the target" "$(git -C "$CO" symbolic-ref --short HEAD) $(git -C "$CO" merge-base main HEAD)" "l1 $BASEL"
TIP=$(git -C "$CO" rev-parse HEAD)
run bash "$LAUNCH" launch "$TP" --in-place; expect "a launch while it waits for approval" 0
for i in $(seq 1 150); do [ "$(cut -f2 "$TP/delivery/ledger.tsv" | grep -cx launch)" -ge 2 ] && break; sleep 0.2; done
until_status AWAITING_APPROVAL 20; is "leaves it waiting for approval" "$(bash "$LAUNCH" status "$TP" | head -1)" "state=AWAITING_APPROVAL"
run bash "$LAUNCH" status "$TP" --land
is "what he reads before approving names each commit and the final gates' result" "$(grep -c 'add line 1' <<< "$OUT") $(grep -c 'green' <<< "$OUT")" "1 1"
: > "$TP/delivery/stop"
run bash "$LAUNCH" land "$TP"; expect "the owner approves the landing (clearing any stale stop)" 0
until_status LANDED 60; is "the target is fast-forwarded to the topic" "$(git -C "$T/l1-repo" rev-parse main)" "$TIP"
for i in $(seq 1 150); do cut -f2 "$TP/delivery/ledger.tsv" | grep -qx cleanup && break; sleep 0.2; done   # the clean-up follows the landing
cut -f2 "$TP/delivery/ledger.tsv" | grep -qx cleanup || no "the landing records its clean-up"
is "and the run's checkout and branch are gone" "$([ -e "$CO" ] && echo kept)$(git -C "$T/l1-repo" branch --list l1)" ""
run bash "$LAUNCH" status "$TP" --land
is "status --land still lists landed commits after cleanup removed the topic checkout" "$RC $(grep -c 'add line 1' <<< "$OUT") $(grep -c 'cannot change to' <<< "$OUT")" "0 1 0"
run bash "$LAUNCH" amend "$TP" --text "one more"; expect "a landed topic is not handed back" 1
NO_CHECKOUT=1 topic l2
run bash "$LAUNCH" land "$TP"; expect "an approval before the topic waits for one is refused" 1
is "and records none" "$([ -e "$TP/delivery/approved" ] && echo recorded)" ""
run bash "$LAUNCH" launch "$TP" --in-place; expect "a plan the owner has not signed is refused" 1
is "and nothing is started" "$([ -e "$TP/delivery/supervisor" ] && echo started)$([ -e "$CO" ] && echo checkout)" ""
run bash "$LAUNCH" amend "$TP" --text "smaller"; expect "a plan delivery has not started on is not handed back from here" 1
NO_CHECKOUT=1 topic l12; subst "s#^reviewer.backend=.*#reviewer.backend=absent#" "$TP/topic.kv"; signed
sed 's|^cmd.version=.*|cmd.version=/nonexistent/cli --version|' "$RC_DIR/backends/fake.kv" > "$RC_DIR/backends/absent.kv"
run bash "$LAUNCH" launch "$TP" --in-place; expect "a role whose CLI is not installed is refused at launch, by name" 1 "reviewer cannot start a session" "absent CLI is not installed"
is "before anything starts" "$([ -e "$TP/delivery/supervisor" ] && echo started)$([ -e "$CO" ] && echo checkout)" ""
NO_CHECKOUT=1 topic l3; signed; git -C "$T/l3-repo" branch -q l3 main; git -C "$T/l3-repo" checkout -q l3; git -C "$T/l3-repo" commit -q --allow-empty -m stray; git -C "$T/l3-repo" checkout -q main
run bash "$LAUNCH" launch "$TP" --in-place; expect "a topic branch holding commits the target does not is refused" 1
topic l3b; signed; git -C "$CO" commit -q --allow-empty -m stray
run bash "$LAUNCH" launch "$TP" --in-place; expect "and so is one whose checkout is there already" 1
topic l4; signed
printf 'reason=blocked\nslice=s1\nstep=implement\nt=1\nid=1.1\nnotified=1\nresolved=0\ndetail=a question\n' > "$TP/delivery/park"
mkdir -p "$TP/delivery/rulings"; printf 'park: 0.9\nscope: slice\n\nan answer to an earlier park\n' > "$TP/delivery/rulings/s1.1.md"
run bash "$LAUNCH" launch "$TP" --in-place; expect "a park that needs the owner is not left without his ruling, an earlier park's ruling not counting" 1
run bash "$LAUNCH" rule "$TP" --accept --text "so be it"; expect "accepting answers only a second review that still blocks" 1
run bash "$LAUNCH" rule "$TP" --pilot --text "use the second option"; expect "the pilot rules on it itself" 0
run bash "$LAUNCH" launch "$TP" --in-place; expect "and the topic goes on" 0
until_status AWAITING_APPROVAL 60
is "the ruling and the end of the park are in the ledger" "$(cut -f2 "$TP/delivery/ledger.tsv" | sed -n '2,3p' | tr '\n' ' ')" "ruling unpark "
is "bound to that park" "$(awk -F'\t' '$2 == "ruling"' "$TP/delivery/ledger.tsv" | tr '\t' '\n' | sed -n 's/^file=//p')" "s1.2.md"
run bash "$LAUNCH" status "$TP" --land
is "the landing report marks the pilot's ruling as the pilot's, and no other" "$(grep -c "(the pilot's)" <<< "$OUT") $(grep -c "s1.2.md (the pilot's)" <<< "$OUT")" "1 1"

NO_CHECKOUT=1 topic l5; signed; subst "s#^gate.final.lines=.*#gate.final.lines=test -e '$T/l5-ok'#" "$TP/topic.kv"
run bash "$LAUNCH" launch "$TP" --in-place; until_status PARKED 60
run bash "$LAUNCH" launch "$TP" --in-place; expect "a final gate red, launched again with no ruling: the plan waits for planning" 1
: > "$T/l5-ok"; run bash "$LAUNCH" rule "$TP" --text "the build server was down; it is back"
run bash "$LAUNCH" launch "$TP" --in-place; expect "a final gate red for a cause outside the topic, put right and ruled on" 0
until_status AWAITING_APPROVAL 60
is "lands again from aligning, the plan not handed back" "$(bash "$LAUNCH" status "$TP" | head -1)$([ -e "$TP/plan.amend" ] && echo ' amend')" "state=AWAITING_APPROVAL"
NO_CHECKOUT=1 topic l16; signed
printf 'reason=prepare_failed\nslice=-\nstep=start\nt=1\nid=1.1\nnotified=1\nresolved=0\ndetail=outside failure\n' > "$TP/delivery/park"
run bash "$LAUNCH" rule "$TP" --text "fix the outside cause"; expect "a start-check ruling is accepted" 0
is "its scope matches the topic-wide filename" "$(sed -n 's/^scope: //p' "$TP/delivery/rulings/topic.1.md")" topic
NO_CHECKOUT=1 topic l18; signed; printf 'reason=gates_red_at_start\nslice=-\nstep=start\nt=1\nid=1.1\nnotified=1\nresolved=0\ndetail=red\n' > "$TP/delivery/park"
run bash "$LAUNCH" launch "$TP" --in-place; expect "a start check put right outside launches again with no ruling" 0; until_status AWAITING_APPROVAL 60
NO_CHECKOUT=1 topic l6; signed; printf '%s\tawait_approval\t-\tx\th' "$(date +%s)" > "$TP/delivery/ledger.tsv"
run bash "$LAUNCH" land "$TP"; expect "an approval row still being written is no approval to give" 1
# host agent environment isolation and Linux user-systemd scope detachment for launch.sh
cgroup_of() { awk -F: '$1 == "0" || $2 == "name=systemd" { print $3; exit }' "/proc/$1/cgroup" 2>/dev/null; }
sup_gone() { local p=$1 i; for ((i = 0; i < 50; i++)); do ! kill -0 "$p" 2>/dev/null && return 0; sleep 0.1; done; return 1; }
NO_CHECKOUT=1 topic l19; signed
implementer 'turn() {
  printf "bad=%s%s%s%s|proxy=%s|codex=%s|xdg=%s,%s|hp=%s,%s" \
    "${CLAUDECODE:-}" "${CLAUDE_CODE_ENTRYPOINT:-}" "${CODEX_INTERNAL_ORIGINATOR_OVERRIDE:-}" "${CLAUDE_CONFIG_DIR:-}" \
    "${NODE_USE_ENV_PROXY:-}" "${CODEX_HOME:-}" "${XDG_CONFIG_HOME:-}" "${XDG_STATE_HOME:-}" "${HOME:+set}" "${PATH:+set}" > "$DIR/../../env"
  printf "x\n" >> a.txt; git commit -q -am "add a line"; result status=done; end_turn
}'
run env CLAUDECODE=1 CLAUDE_CODE_ENTRYPOINT=host-ade CLAUDE_CONFIG_DIR="$T/parent-claude" \
  CODEX_INTERNAL_ORIGINATOR_OVERRIDE="host-ade" NODE_USE_ENV_PROXY=1 CODEX_HOME="$T/user-codex" \
  bash "$LAUNCH" launch "$TP" --in-place
until_status AWAITING_APPROVAL 60
is "launch strips parent agent runtime vars from the supervisor while keeping proxy, CODEX_HOME, XDG, HOME and PATH" \
  "$RC $(cat "$TP/delivery/env" 2>/dev/null)" \
  "0 bad=|proxy=1|codex=$T/user-codex|xdg=$XDG_CONFIG_HOME,$XDG_STATE_HOME|hp=set,set"
NO_CHECKOUT=1 topic l20; signed
implementer 'turn() { printf "%s|%s" "${CLAUDE_CONFIG_DIR-unset}" "${CLAUDE_EFFORT-unset}" > "$DIR/../../env"; printf "x\n" >> a.txt; git commit -q -am "add a line"; result status=done; end_turn; }'
run env -u CLAUDECODE -u CLAUDE_CODE_ENTRYPOINT -u CLAUDE_CODE_SESSION_ID CLAUDE_CONFIG_DIR="$T/user-claude" CLAUDE_EFFORT=high \
  bash "$LAUNCH" launch "$TP" --in-place
until_status AWAITING_APPROVAL 60
is "launch preserves CLAUDE_CONFIG_DIR in a plain shell while still clearing runtime vars" \
  "$RC $(cat "$TP/delivery/env" 2>/dev/null)" "0 $T/user-claude|unset"
if bash -c '. "$1/runner/lib/platform.sh"; plat_user_systemd' _ "$ROOT"; then
  scope_case() {
    local id=$1; shift; NO_CHECKOUT=1 topic "$id"; signed
    implementer 'turn() { printf "which?\n" > "$DIR/question.md"; result status=blocked; end_turn; }'
    run env "$@" bash "$LAUNCH" launch "$TP" --in-place; until_status PARKED 60
    sup=$(kvf "$TP/delivery/supervisor" pid); cg=$(cgroup_of "$sup"); run bash "$LAUNCH" stop "$TP"
  }
  mine=$(cgroup_of $$)
  scope_case l21; is "with Linux user systemd, launch detaches supervise.sh into its own transient .scope and stop still ends it" \
    "$RC $([[ $cg == *.scope ]] && echo scope) $([ "$cg" != "$mine" ] && echo detached) $(sup_gone "$sup" && echo stopped)" "0 scope detached stopped"
  scope_case l22 -u XDG_RUNTIME_DIR; is "without XDG_RUNTIME_DIR, launch falls back to nohup in the caller's cgroup and stop still ends it" \
    "$RC $([ "$cg" = "$mine" ] && echo same) $(sup_gone "$sup" && echo stopped)" "0 same stopped"
  mkdir -p "$T/bad-sd"; printf '#!/bin/sh\nexit 1\n' > "$T/bad-sd/systemd-run"; chmod +x "$T/bad-sd/systemd-run"
  scope_case l23 PATH="$T/bad-sd:$PATH"; is "when systemd-run is refused, launch falls back cleanly to nohup and stop still ends it" \
    "$RC $([ "$cg" = "$mine" ] && echo same) $(sup_gone "$sup" && echo stopped)" "0 same stopped"
else
  ok "(SKIP: user systemd is not available on this host; supervisor scope detachment not asserted)"
fi
WF="$T/wf"; mkdir -p "$WF"; cp -R "$ROOT/contract" "$ROOT/runner" "$ROOT/delivery-workflow" "$WF/"
git -C "$WF" init -q; git -C "$WF" add -A; git -C "$WF" commit -q -m "a workflow"; git -C "$WF" tag -a v1 -m "Initial release."
NO_CHECKOUT=1 topic l7; signed; implementer 'turn() { sleep 3; printf "x\n" >> a.txt; git commit -q -am "add a line"; result status=done; end_turn; }'
run bash "$WF/delivery-workflow/launch.sh" launch "$TP"; expect "launched from a checkout of the workflow" 0
is "the topic runs from one of its own, at the commit it was launched with" "$(kvf "$TP/delivery/workflow" path) $(kvf "$TP/delivery/workflow" commit)" "$WF-l7 $(git -C "$WF" rev-parse HEAD)"
for i in $(seq 1 50); do [ -e "$TP/delivery/sessions/s1-implementer-1/pane.log" ] && break; sleep 0.2; done
bash "$WF/delivery-workflow/launch.sh" stop "$TP" > /dev/null; until_status PARKED 60
git -C "$WF" commit -q --allow-empty -m "a later workflow"
run bash "$WF/delivery-workflow/launch.sh" launch "$TP" --adopt; expect "an untagged workflow commit is refused by launch --adopt" 1 "no annotated release tag"
git -C "$WF" tag -a v2 -m "Adopt from v1; no migration needed."
run bash "$WF/delivery-workflow/launch.sh" launch "$TP" --adopt; expect "a newer version is not taken on while a session of the topic lives" 1
is "the topic stays on its own, parked, its notice still repeated, without printing adoption notes" \
  "$(kvf "$TP/delivery/workflow" commit) $(bash "$LAUNCH" status "$TP" | head -1 | cut -d' ' -f1) $(kill -0 "$(kvf "$TP/delivery/supervisor" pid)" 2>/dev/null && echo repeated) $(grep -c 'adopted v2' <<< "$OUT")" \
  "$(git -C "$WF" rev-parse HEAD~1) state=PARKED repeated 0"
bash "$WF-l7/runner/run.sh" stop "$TP/delivery/sessions/s1-implementer-1" > /dev/null 2>&1
run bash "$WF/delivery-workflow/launch.sh" launch "$TP" --adopt; expect "once the session has ended, it is" 0
is "and the topic runs it, printing the release notes once" \
  "$(kvf "$TP/delivery/workflow" commit) $(grep -c 'adopted v2 (.*) from v1' <<< "$OUT") $(grep -c 'Adopt from v1; no migration needed\.' <<< "$OUT")" "$(git -C "$WF" rev-parse HEAD) 1 1"
NO_CHECKOUT=1 topic l10; signed; implementer 'turn() { sleep 3; printf "x\n" >> a.txt; git commit -q -am "add a line"; result status=done; end_turn; }'
run bash "$WF-l7/delivery-workflow/launch.sh" launch "$TP"; expect "launched from another topic's checkout of the workflow" 0
is "the topic gets its own, named after the main checkout" "$(kvf "$TP/delivery/workflow" path)$([ -e "$WF-l7-l10" ] && echo ' nested')" "$WF-l10"
for i in $(seq 1 50); do [ -e "$TP/delivery/sessions/s1-implementer-1/pane.log" ] && break; sleep 0.2; done
bash "$WF-l10/delivery-workflow/launch.sh" stop "$TP" > /dev/null; until_status PARKED 60
run bash "$WF-l10/delivery-workflow/launch.sh" launch "$TP" --adopt; expect "the topic's own checkout has no other version to adopt" 1 "no other version"
is "and the park stands as it was" "$(kvf "$TP/delivery/park" resolved) $(kvf "$TP/delivery/park" reason)" "0 operator_stop"
bash "$WF-l10/runner/run.sh" stop "$TP/delivery/sessions/s1-implementer-1" > /dev/null 2>&1
NO_CHECKOUT=1 topic l8; signed; implementer 'turn() { printf "which one?\n" > "$DIR/question.md"; result status=blocked; end_turn; }'
run bash "$LAUNCH" launch "$TP" --in-place; until_status PARKED 60
run bash "$LAUNCH" launch "$TP" --in-place; expect "a launch without the ruling its park needs is refused" 1
is "and the park's notice is still repeated" "$(kill -0 "$(kvf "$TP/delivery/supervisor" pid)" 2>/dev/null && echo repeated) $(bash "$LAUNCH" status "$TP" | head -1 | cut -d' ' -f1)" "repeated state=PARKED"
run bash "$LAUNCH" amend "$TP" --text "split the question out"; expect "the owner may hand the plan back instead" 0
run bash "$LAUNCH" launch "$TP" --in-place; expect "and the next launch needs no ruling for the park" 0
for i in $(seq 1 300); do [ -e "$TP/plan.amend" ] && break; sleep 0.2; done; until_status PARKED 60
is "it hands the plan back in his words, before any step" "$(kvf "$TP/delivery/park" reason) $(hdr_cause "$TP/plan.amend") $(grep -c 'split the question out' "$TP/plan.amend") $(session_dirs s1 implementer)" "plan_amend owner 1 1"
run bash "$LAUNCH" amend "$TP" --text "and again"; expect "and once handed back, not again" 1
NO_CHECKOUT=1 topic l11; signed; implementer 'turn() { printf "which one?\n" > "$DIR/question.md"; result status=blocked; end_turn; }'
run bash "$LAUNCH" launch "$TP" --in-place; until_status PARKED 60
run bash "$LAUNCH" redo "$TP" --from s1 --text "begin it again"; expect "a slice under way may be done again" 0
run bash "$LAUNCH" launch "$TP" --in-place; expect "and the next launch needs no ruling for the park it was in" 0
for i in $(seq 1 300); do [ -d "$TP/delivery/sessions/s1-implementer-2" ] && break; sleep 0.2; done; until_status PARKED 60
is "it begins the slice again in a fresh session, the first one ended" "$(session_dirs s1 implementer) $(kvf "$TP/delivery/sessions/s1-implementer-1/session.kv" state)" "2 ended"

NO_CHECKOUT=1 topic l9; signed
run bash "$LAUNCH" launch "$TP" --in-place; until_status AWAITING_APPROVAL 60
run bash "$LAUNCH" rule "$TP" --text "make the line a sentence"; expect "the owner may refuse the approval" 0
until_status PARKED 60
is "which hands the plan back with his words" "$(kvf "$TP/delivery/park" reason) $(hdr_cause "$TP/plan.amend") $(grep -c 'make the line a sentence' "$TP/plan.amend")" "plan_amend owner 1"
printf 'commit: 1 one more\n\n## What\n\na line more\n\n## Why\n\nthe owner asked\n\n## Self-check\n\ncase four\n' > "$TP/plan/slices/s2.md"
printf 's2\n' >> "$TP/plan/order"; rm "$TP/plan.amend"; signed
run bash "$LAUNCH" launch "$TP" --in-place; until_status AWAITING_APPROVAL 90
is "amended and launched, it is put to him again once its new slice is done" "$(kinds | tr ' ' '\n' | grep -c '^await_approval$') $(kinds | tr ' ' '\n' | grep -c '^slice_done$')" "2 2"

NO_CHECKOUT=1 topic l13; signed
run bash "$LAUNCH" launch "$TP" --in-place; until_status AWAITING_APPROVAL 60
: > "$TP/delivery/approved"
run bash "$LAUNCH" redo "$TP" --from s1 --text "do it again"; expect "redo after an earlier approval is accepted" 0
run bash "$LAUNCH" launch "$TP" --in-place; expect "the redo starts" 0
for i in $(seq 1 300); do [ "$(kinds | tr ' ' '\n' | grep -c '^await_approval$')" -ge 2 ] && break; sleep 0.2; done
until_status AWAITING_APPROVAL 60 || no "the redo settles before its assertions"
is "the old approval is not used for the replacement head: approval is asked again" "$(kinds | grep -c landed) $(kinds | tr ' ' '\n' | grep -c '^await_approval$') $(bash "$LAUNCH" status "$TP" | head -1)" "0 2 state=AWAITING_APPROVAL"
is "and that old approval is gone" "$([ -e "$TP/delivery/approved" ] && echo present || echo absent)" absent
NO_CHECKOUT=1 topic l14; signed
run bash "$LAUNCH" launch "$TP" --in-place; until_status AWAITING_APPROVAL 60
cp "$TP/plan/context.md" "$T/l14-context"; printf 'more\n' >> "$TP/plan/context.md"
run bash "$LAUNCH" land "$TP"; expect "land refuses a plan changed since the owner signed it" 1 "not the one the owner signed"
is "and records no approval" "$([ -e "$TP/delivery/approved" ] && echo present || echo absent)" absent
mv "$T/l14-context" "$TP/plan/context.md"
run bash "$LAUNCH" redo "$TP" --from s1 --text "do it again"; expect "a pending redo is recorded" 0
is "monitor hides AWAITING_APPROVAL while redo is pending" "$(bash "$LAUNCH" status "$TP" | head -1)" "state=BETWEEN_STEPS"
run bash "$LAUNCH" status "$TP" --land; is "status --land hides a withdrawn approval once redo is pending" "$RC $(grep -c 'not waiting for approval' <<< "$OUT")" "0 1"
run bash "$LAUNCH" land "$TP"; expect "land refuses while redo is pending" 1
is "and cannot create a new approval for it" "$([ -e "$TP/delivery/approved" ] && echo present || echo absent)" absent
NO_CHECKOUT=1 topic l15; signed
run bash "$LAUNCH" launch "$TP" --in-place; until_status AWAITING_APPROVAL 60
: > "$TP/delivery/approved"
run bash "$LAUNCH" amend "$TP" --text "change the plan"; expect "a pending amendment is recorded" 0
is "monitor hides AWAITING_APPROVAL while amend is pending" "$(bash "$LAUNCH" status "$TP" | head -1)" "state=BETWEEN_STEPS"
is "which also withdraws the old approval" "$([ -e "$TP/delivery/approved" ] && echo present || echo absent)" absent
run bash "$LAUNCH" land "$TP"; expect "land refuses while an amendment is pending" 1

# startup confirmation, safe rollback on pre-conductor failure, and PID-reuse safety
mkdir -p "$T/bad-nohup"; printf '#!/bin/sh\necho "nohup-refused" >&2\nexit 71\n' > "$T/bad-nohup/nohup"; chmod +x "$T/bad-nohup/nohup"
NO_CHECKOUT=1 topic l24; signed
printf 'reason=gates_red_at_start\nslice=-\nstep=start\nt=1\nid=1.1\nnotified=1\nresolved=0\ndetail=red\n' > "$TP/delivery/park"
printf 'pid=%s\nstart=0\nt=1\nrepeats=0\ncrashes=0\n' "$$" > "$TP/delivery/supervisor"   # reused PID: wrong start time
run env -u XDG_RUNTIME_DIR PATH="$T/bad-nohup:$PATH" bash "$LAUNCH" launch "$TP" --in-place
expect "launch refuses when nohup exits before supervise.sh takes over (plain fallback)" 1 "restored"
is "and restores the park with no fake launch row" "$(kvf "$TP/delivery/park" resolved) $([ -e "$TP/delivery/ledger.tsv" ] && echo led || echo none)" "0 none"
if bash -c '. "$1/runner/lib/platform.sh"; plat_user_systemd' _ "$ROOT"; then
  run env PATH="$T/bad-nohup:$PATH" bash "$LAUNCH" launch "$TP" --in-place
  expect "and refuses and restores on the user-systemd path too" 1 "restored"
  is "park still unresolved after systemd-path failure" "$(kvf "$TP/delivery/park" resolved)" "0"
fi
run bash "$LAUNCH" launch "$TP" --in-place; expect "a clean retry succeeds despite the stale supervisor record" 0
until_status AWAITING_APPROVAL 60
run env -u XDG_RUNTIME_DIR PATH="$T/bad-nohup:$PATH" bash "$LAUNCH" land "$TP"
expect "land refuses and removes approval when supervisor exits before conductor" 1 "approval was not kept"
is "approval file is rolled back" "$([ -e "$TP/delivery/approved" ] && echo present || echo absent)" absent
run env -u XDG_RUNTIME_DIR PATH="$T/bad-nohup:$PATH" bash "$LAUNCH" rule "$TP" --text "split it"
expect "approval refusal reports startup failure while keeping the owner's ruling" 1 "recorded, but the supervisor"
is "the owner's ruling is preserved" "$(ls "$TP/delivery/rulings"/land.*.md 2>/dev/null | grep -c .)" "1"

# read-only status --roles preview (effort, per-slice same-model warning, running vs next launch, live session diff)
NO_CHECKOUT=1 topic l26; signed
printf 'slice.s1.implementer.effort=xhigh\nslice.s1.implementer.model=%s\n' "$(kvf "$TP/topic.kv" reviewer.model)" >> "$TP/topic.kv"
st26=$(bash -c '. "$1/runner/lib/platform.sh"; plat_starttime "$2"' _ "$ROOT" $$); mkdir -p "$TP/delivery/sessions/s1-implementer-1"
printf 'state=idle\nrole=implementer\nbackend=fake\nmodel=old\neffort=high\npane_pid=%s\npane_start=%s\nserver_pid=%s\nserver_start=%s\n' "$$" "$st26" "$$" "$st26" > "$TP/delivery/sessions/s1-implementer-1/session.kv"
run bash "$LAUNCH" status "$TP" --roles
is "status --roles shows effort, slice override, per-slice same-model warning, running vs next diff, and live mismatch" \
  "$RC $(grep -c 'xhigh' <<< "$OUT") $(grep -c 'slice s1: reviewer shares' <<< "$OUT") $(grep -c 'next launch differs' <<< "$OUT") $(grep -c 'replaced on next step' <<< "$OUT")" "0 2 1 1 1"
rm -f "$TP/delivery/topic.kv"; run bash "$LAUNCH" status "$TP" --land
is "status --land before first launch reports not waiting without missing-file noise" "$RC $(grep -c 'not waiting for approval' <<< "$OUT") $(grep -c 'No such file' <<< "$OUT")" "0 1 0"
run bash "$LAUNCH" rule "$TP" --text; r1=$RC; o1=$OUT; run bash "$LAUNCH" amend "$TP" --file; r2=$RC; o2=$OUT; run bash "$LAUNCH" redo "$TP" --from; r3=$RC; o3=$OUT
is "missing option values exit 2 with usage instead of unbound variable" "$r1 $r2 $r3 $(grep -c 'unbound variable' <<< "$o1$o2$o3")" "2 2 2 0"

fi; section_end
if section supervise; then
echo "supervise.sh"
# a notification command that keeps what it is given
printf '#!/bin/sh\nprintf "%%s %%s\\n" "$NOTIFY_LEVEL" "$1" >> "%s/notices"\n' "$T" > "$T/notify.sh"
echo "notify.cmd=sh $T/notify.sh" >> "$RC_DIR/runner.kv"
sent() { awk -v e="${1:-park.blocked}" '$2 == e { n++ } END { print n + 0 }' "$T/notices" 2>/dev/null || echo 0; }   # [<event>]: how many notices of it were sent
topic t111; implementer 'turn() { printf "which one?\n" > "$DIR/question.md"; result status=blocked; end_turn; }'; run bash "$CONDUCTOR" "$TP"; subst 's/^notified=1$/notified=0/' "$TP/delivery/park"; : > "$T/notices"; run bash "$CONDUCTOR" "$TP"
is "a park whose conductor stopped before its notice is noticed once started again, its row not written again" "$RC $(sent park.blocked) $(kinds | tr ' ' '\n' | grep -c '^park$')" "20 1 1"; : > "$T/notices"
topic screen; printf 'old screen\n' > "$T/old-screen"
run bash -c '. "$1/lib.sh"; TOPIC=$2; SLICE=s1; STEP=test; PROG=check; ledger() { :; }; notice() { return 0; }; park first detail "$3"' _ "$HERE" "$TP" "$T/old-screen"
expect "a park with a screen stores it" 20
is "the screen exists" "$([ -e "$TP/delivery/park.screen" ] && echo present || echo absent)" present
run bash -c '. "$1/lib.sh"; TOPIC=$2; SLICE=s1; STEP=test; PROG=check; ledger() { :; }; notice() { return 0; }; park second detail' _ "$HERE" "$TP"
expect "a later park without a screen does not inherit it" 20
is "the old screen is gone" "$([ -e "$TP/delivery/park.screen" ] && echo present || echo absent)" absent
gate_start() { # <name>: one completed-pass announcement and one release per supervisor loop
  GATE="$T/supervise-gate.$1"; mkdir "$GATE"; mkfifo "$GATE/ready" "$GATE/release"
  exec 3<> "$GATE/ready" 4<> "$GATE/release"
}
next_loop() { local event; IFS= read -r -t 60 event <&3; }
release_loop() { printf 'go\n' >&4; }
step() { release_loop && next_loop; }
until_stopped() { local i; for ((i = 0; i < 300; i++)); do ! kill -0 "$SUP" 2>/dev/null && return 0; sleep 0.2; done; return 1; }
# sleep 1 announces a completed pass and waits for its one release; crash retry sleep 5 stays short
cat > "$T/bin/sleep" <<'EOF'
#!/bin/bash
if [ "${1:-}" = 1 ] && [ -n "${SUPERVISE_GATE:-}" ]; then
  printf 'loop\n' > "$SUPERVISE_GATE/ready"
  IFS= read -r _ < "$SUPERVISE_GATE/release"
else
  exec /bin/sleep 0.2
fi
EOF
chmod +x "$T/bin/sleep"
topic t28; implementer 'turn() { printf "which?\n" > "$DIR/question.md"; result status=blocked; end_turn; }'
gate_start t28
SUPERVISE_GATE="$GATE" PATH="$T/bin:$PATH" bash "$HERE/supervise.sh" "$TP" > /dev/null 2>&1 3>&- 4>&- & SUP=$!
next_loop || no "the initial supervisor pass reaches its gate"
is "a park sends its notice" "$(sent)" "1"
echo 2700 > "$T/clock"; step || no "the first repeat reaches its next gate"
is "which is repeated after an interval with nobody answering" "$(sent)" "2"
echo 2800 > "$T/clock"; PATH="$T/bin:$PATH" bash "$LAUNCH" ack "$TP" > /dev/null
echo 5500 > "$T/clock"
is "an ack holds the next repeat" "$(step && echo polled) $(sent)" "polled 2"
echo 8200 > "$T/clock"; step || no "the post-ack repeat reaches its next gate"
is "and only that one" "$(sent)" "3"
for c in 10900 13600 16300 19000; do echo "$c" > "$T/clock"; step || no "a repeat reaches its next gate"; done
echo 21700 > "$T/clock"; release_loop
is "after six repeats one more says they stop, and they do" "$(until_stopped && sent) $(kill -0 "$SUP" 2>/dev/null && echo running)" "8 "
# a plan handed back is planning's to answer: a repeat waits while planning is
# at work on it, and comes back once nothing there has changed for an interval
topic t30; implementer 'turn() { printf "x\n" >> a.txt; git commit -q -am "add a line"; result status=done; end_turn; }'
reviewer 'turn() { printf "the plan cannot hold here\n" > "$DIR/amend.md"; result status=done verdict=plan_amend; end_turn; }'
gate_start t30; echo 0 > "$T/clock"
SUPERVISE_GATE="$GATE" PATH="$T/bin:$PATH" bash "$HERE/supervise.sh" "$TP" > /dev/null 2>&1 3>&- 4>&- & SUP=$!
next_loop || no "the plan_amend supervisor reaches its first gate"
echo 2700 > "$T/clock"; step || no "the plan_amend repeat reaches its next gate"
is "a plan handed back is repeated while nothing shows planning at work on it" "$(sent park.plan_amend)" "2"
perl -e 'utime(time - 5, time - 5, $ARGV[0])' "$TP/delivery/supervisor"   # its last look was a moment ago
printf 'and a closing line\n' >> "$TP/plan/slices/s1.md"
echo 5400 > "$T/clock"
is "a change to the plan since the last look holds the repeat" "$(step && echo polled) $(sent park.plan_amend)" "polled 2"
echo 8100 > "$T/clock"; step || no "the resumed plan_amend repeat reaches its next gate"
is "and once nothing changed for an interval, the repeats come back" "$(sent park.plan_amend)" "3"
kill "$SUP" 2>/dev/null; release_loop; wait "$SUP" 2>/dev/null
topic t29; mv "$TP/plan" "$TP/plan.away"
run env PATH="$T/bin:$PATH" bash "$HERE/supervise.sh" "$TP"; expect "a conductor that keeps crashing is started again, and the third crash stops it" 1
is "with a notice" "$(sent crashed)" "1"
is "and its record says it stopped" "$(kvf "$TP/delivery/supervisor" stopped)" "crashes"

fi; section_end
if section crash-slice; then
echo "a slice whose implementer's session ends once it builds, then a blocking fix and a rule fix, its conductor stopped at any ledger row"
stops "each row" c1 1 "22.notes" 'topic c1; acting :; judging fixes conforms; printf "%s\n" "eval \"orig_\$(declare -f turn)\"; turn() { b=\$(grep -cx built a.txt); orig_turn \"\$@\"; [ \"\$b\" != 0 ] || quit; }" >> "$TP.implementer"' C
from c1 4.after; printf 'status=blocked\n' > "$TP/delivery/sessions/s1-implementer-1/result.kv"; run bash "$CONDUCTOR" "$TP"
is "an implementer's result changed while the conductor was down is unreadable, and nothing is reviewed" "$RC $(kvf "$TP/delivery/park" reason) $(cut -f2 "$TP/delivery/ledger.tsv" | grep -cx review)" "20 session_unreadable 0"
from c1 6.before; bash "$LAUNCH" amend "$TP" --text more > /dev/null; bash "$CONDUCTOR" "$TP" > /dev/null 2>&1; printf 'and a closing line\n' >> "$TP/plan/slices/s1.md"; rm "$TP/plan.amend"; answered; run bash "$CONDUCTOR" "$TP"
is "the amended slice's first review is a fresh one, and the one that read it before is ended" "$RC $(awk -F'\t' '$2 == "unpark" { u = 1 } u && $2 == "review" { print $6, $8; exit }' "$TP/delivery/ledger.tsv") $(kvf "$TP/delivery/sessions/s1-reviewer-1/session.kv" state)" "0 round=1 dir=s1-reviewer-2 ended"
from c1 6.before; subst 's/^state=idle$/state=running/' "$TP/delivery/sessions/s1-reviewer-1/session.kv"; mv "$WF/runner/run.sh" "$WF/runner/run.inner.sh"; printf '#!/bin/bash\n[ "$1" != wait ] || { sed "s/^state=running$/state=idle/" "$2/session.kv" > "$2/session.t" && mv "$2/session.t" "$2/session.kv"; }\nexec bash "%s" "$@"\n' "$WF/runner/run.inner.sh" > "$WF/runner/run.sh"
run bash "$CONDUCTOR" "$TP"; mv "$WF/runner/run.inner.sh" "$WF/runner/run.sh"; is "a step that ended while it was being taken up is taken as it ended, not sent again" "$RC $(ls -d "$TP"/delivery/sessions/s1-reviewer-*/ | grep -c .)" "0 2"
from c1 6.before; subst 's/^state=idle$/state=running/' "$TP/delivery/sessions/s1-reviewer-1/session.kv"; rm "$TP/delivery/sessions/s1-reviewer-1/outcome.kv"; mv "$WF/runner/run.sh" "$WF/runner/run.inner.sh"; printf '#!/bin/bash\n[ "$1" != wait ] || exit 2\nexec bash "%s" "$@"\n' "$WF/runner/run.inner.sh" > "$WF/runner/run.sh"
run bash "$CONDUCTOR" "$TP"; mv "$WF/runner/run.inner.sh" "$WF/runner/run.sh"; is "one another runner still waits on parks with its step left open" "$RC $(kvf "$TP/delivery/park" reason) $(grep -F $'\tdir=s1-reviewer-1\t' "$TP/delivery/ledger.tsv" | tail -1 | grep -c $'\toutcome=running')" "20 session_unreadable 1"

fi; section_end
if section crash-redo; then
echo "a slice done again by the owner's redo, its conductor stopped at any ledger row"
stops "a slice done again by the owner's redo, from the redo on" c7 '$2 == "launch" && NR > 1' "13.redo_kept 13.redo_reset 21.notes" 'topic c7; acting :; judging conforms conforms' C 'bash "$LAUNCH" redo "$TP" --from s1 --text again > /dev/null' C
fi; section_end
if section crash-landing; then
echo "landings, their conductor stopped at any ledger row"
stops "a conflict resolved, with a blocking fix and a rule fix, from the rebase on" c2 '$2 == "rebase_begin"' "11.rebase_conflict" 'topic c2; acting "$against"; judging conforms fixes' C
from c2 15.before; printf 'status=done\nverdict=conforms\nnote=late\n' > "$TP/delivery/sessions/land-reviewer-1/result.kv"; run bash "$CONDUCTOR" "$TP"
is "a landing review's result changed while the conductor was down is unreadable, and not recorded" "$RC $(kvf "$TP/delivery/park" reason) $(awk -F'\t' '$2 == "review" && $3 == "land"' "$TP/delivery/ledger.tsv" | grep -c .)" "20 session_unreadable 0"
fi; section_end
if section crash-review; then
echo "a second review that still blocks, its conductor stopped at any ledger row"
RCS=" 20 0" stops "a second review that still blocks, accepted by the owner, from that review on" c3 '$2 == "review" && /\tround=2\t/' "" 'topic c3; acting "$against"; judging conforms always' C 'rule_ok accept' C
fi; section_end
if section crash-rebase; then
echo "a rebase with no conflict, its anchor changed on the target, stopped at any ledger row"
stops "a rebase with no conflict, its anchor changed on the target, from the rebase on" c4 '$2 == "rebase_begin"' "" 'topic c4; git -C "$T/c4-repo" worktree add -q --detach "$T/c4-pin" main; bash "$ROOT/contract/anchor.sh" pin "$TP" product "$T/c4-pin" > /dev/null; bash "$ROOT/contract/anchor.sh" add "$TP" product a.txt 1 1 one > /dev/null; acting '\''printf "ONE\ntwo\n" > a.txt && git commit -q -am beside'\''; judging conforms conforms' C
fi; section_end
if section crash-approval; then
echo "an approval a later conflict withdraws, its conductor stopped at any ledger row"
stops "an approval a later conflict withdraws, in the run after it" c5 '$2 == "launch" && NR > 1' "14.rebase_conflict" 'topic c5; acting :; judging conforms conforms' C '( cd "$T/c5-repo" && eval "$against" ); : > "$TP/delivery/approved"' C
fi; section_end
if section crash-cleanup; then
echo "an approval, then a clean rebase, landed and cleaned away, stopped at any ledger row"
END=cleanup stops "an approval, then a clean rebase, landed and cleaned away" c6 '$2 == "launch" && NR > 1' "17.unbranched 17.unchecked" 'topic c6; acting :; judging conforms conforms' C '( cd "$T/c6-repo" && printf "b\n" > b.txt && git add b.txt && git commit -q -m beside ); : > "$TP/delivery/approved"' C
from c6 11.after; printf 'cause: owner\nbase: x\ndone: s1\nopen: \n\nwhy\n' > "$TP/plan.amend"; run bash "$LAUNCH" land "$TP"
is "a hand-back written while the topic waited for approval, its park not yet: land is refused" "$RC $([ -e "$TP/delivery/approved" ] && echo approved)" "1 "
run bash "$HERE/monitor.sh" "$TP" --once; is "and the panel does not offer it" "$(sed -n 's/^state=//p' <<< "$OUT")" BETWEEN_STEPS
run bash "$CONDUCTOR" "$TP"; is "and the conductor parks for it, landing nothing" "$RC $(kvf "$TP/delivery/park" reason) $(cut -f2 "$TP/delivery/ledger.tsv" | grep -cx landed)" "20 plan_amend 0"
from c6 13.before; setkv "gate.final.ok=test -e $T/c6-ok"; run bash "$CONDUCTOR" "$TP"; : > "$T/c6-ok"; rm -f "$TP/plan.amend"; answered; run bash "$CONDUCTOR" "$TP"
is "a final gate red after the approval, its cause put right outside: the owner is asked again, nothing landed" "$RC $(cut -f2 "$TP/delivery/ledger.tsv" | grep -cx landed) $(tail -1 "$TP/delivery/ledger.tsv" | cut -f2)" "0 0 await_approval"
from c6 11.after; : > "$TP/delivery/approved"; subst 's/^gate.final.lines=.*/gate.final.lines=false/' "$TP/topic.kv" "$TP/delivery/topic.kv"; run bash "$CONDUCTOR" "$TP"
is "a final gate whose command changed since it was green runs again before anything lands" "$RC $(kvf "$TP/delivery/park" reason) $(cut -f2 "$TP/delivery/ledger.tsv" | grep -cx landed)" "20 plan_amend 0"
from c6 11.after; : > "$TP/delivery/approved"; setkv "gate.final.ok=test -e $T/c6-ok4"; run bash "$CONDUCTOR" "$TP"; : > "$T/c6-ok4"; rm -f "$TP/plan.amend"; answered; run bash "$CONDUCTOR" "$TP"
is "a final gate red after the approval, its cause put right outside on the same branch: the owner is asked again" "$RC $(tail -1 "$TP/delivery/ledger.tsv" | cut -f2)" "0 await_approval"
from c6 13.before; setkv "gate.final.ok=test -e $T/c6-ok3"; run env DIE_AFTER="final_gate result=red" bash "$CONDUCTOR" "$TP"; : > "$T/c6-ok3"; run bash "$CONDUCTOR" "$TP"
is "and its conductor stopped once the red was recorded: the plan goes back all the same, nothing landed" "$RC $(kvf "$TP/delivery/park" reason) $(cut -f2 "$TP/delivery/ledger.tsv" | grep -cx landed) $(ls "$TP/delivery" | grep -c '^approved$')" "20 plan_amend 0 0"

fi; section_end
if section monitor; then
echo "monitor.sh and the status readers"
MON="$HERE/monitor.sh"
starttime() { bash -c '. "$1/runner/lib/platform.sh"; plat_starttime "$2"' _ "$ROOT" "$1"; }
mtopic() { # <name>: a topic with a plan of two slices of two commits each and its run's topic.kv; nothing has run
  TP="$T/m-$1"; mkdir -p "$TP/plan/slices" "$TP/delivery/sessions"
  printf 's1\ns2\n' > "$TP/plan/order"
  for s in s1 s2; do printf 'commit: 5 one\ncommit: 5 two\n\n## What\n\nx\n' > "$TP/plan/slices/$s.md"; done
  printf 'repo=%s\ntarget=main\nbranch=m-%s\n' "$REPO" "$1" > "$TP/delivery/topic.kv"
}
NOWT=$(date +%s)
led() { # <seconds before NOWT> <kind> <slice> [<field>...]: a row of the ledger
  local row="$((NOWT - $1))"$'\t'"$2"$'\t'"$3"$'\t'"$C2"$'\t'h f; shift 3
  for f in "$@"; do row+=$'\t'"$f"; done; printf '%s\n' "$row" >> "$TP/delivery/ledger.tsv"
}
driven() { printf 'pid=%s\nstart=%s\nt=%s\nrepeats=0\ncrashes=0\n' "$$" "$(starttime $$)" "$NOWT" > "$TP/delivery/supervisor"; }   # a supervisor runs the topic
pk() { printf 'reason=%s\nslice=s1\nstep=implement\nt=%s\nid=1.1\nnotified=1\nresolved=%s\ndetail=%s\n' "$1" "$NOWT" "${2:-0}" "${3:-which one}" > "$TP/delivery/park"; }   # <reason> [<resolved>] [<detail>]
ses() { # <dir> <state> [<step_t>] [<quiet_t>]: the runner's record of a session, its pane this shell
  mkdir -p "$TP/delivery/sessions/$1"
  printf 'state=%s\nrole=implementer\nbackend=fake\nmodel=m\nname=%s\nsocket=/tmp/%s/workflows\npane_pid=%s\npane_start=%s\nserver_pid=%s\nserver_start=%s\nstep_t=%s\nheld_t=%s\nquiet_t=%s\nstep=1\n' \
    "$2" "$(basename "$TP")-$1" "$(printf 'socket%.0s' 1 2 3 4 5 6 7 8)" "$$" "$SELF_START" "$$" "$SELF_START" "${3:-$((NOWT - 30))}" "$((NOWT - 10))" "${4:-}" > "$TP/delivery/sessions/$1/session.kv"
}
SELF_START=$(starttime $$)
frame() { run bash "$MON" "$TP" --once; }
state_is() { sed -n '1s/^state=\([^ ]*\).*/\1/p' <<< "$OUT"; }
begin() { led "$1" session s1 role=implementer dir=s1-implementer-1 how=start input=implement attempt=1 outcome=running; }   # <when>
mtopic a; frame; is "a topic nothing ran is not started" "$(state_is)" NOT_STARTED
mtopic r; led 100 launch -; led 90 start_check -; led 80 slice_done s1; led 75 review s2 round=1 verdict=conforms dir=x head=y
led 70 slice_done s2; led 60 redo s2 from=x kept=y; frame
is "a slice done again is no longer done, and counts its steps afresh" \
  "$(sed -n 's/^  slices  *//p' <<< "$OUT" | grep -o 's[12][^ ]*' | tr '\n' ' ')$(sed -n 's/.* reviews \([0-9]*\) .*/\1/p' <<< "$OUT")" "s1✓ s2▶ 0"
mtopic s; led 600 launch -; led 590 start_check -; begin 580
frame; is "a run nothing drives stands between two steps" "$(state_is)" BETWEEN_STEPS
is "its clocks stopped where it stopped" "$(sed -n 's/^  slice  *work \([^ ]*\) · down.*/\1/p' <<< "$OUT")" "0m"
driven; frame; is "one its supervisor drives runs" "$(state_is)" RUNNING
ses s1-implementer-1 waiting; frame; is "and waits while its step waits out a quota limit" "$(state_is)" LIMIT_WAIT
pk blocked; frame; is "a park nobody answered stops it, whatever runs, and only a ruling answers it" "$(state_is) $(grep -c 'launch.sh rule' <<< "$OUT")" "PARKED 1"
printf 'reason=review_findings\nslice=s1\nstep=review.3\nt=%s\nid=1.2\nnotified=1\nresolved=0\ndetail=still blocks\n' "$NOWT" > "$TP/delivery/park"
frame; is "a park on review 3 offers --accept or amend and fits 74 columns" \
  "$(state_is) $(grep -c 'launch.sh rule .* --accept' <<< "$OUT") $(grep -c 'launch.sh amend ' <<< "$OUT") $(fits "$OUT" && echo fits)" "PARKED 1 1 fits"
pk operator_stop; frame; is "a park a launch answers says so" "$(state_is) $(grep -c 'launch.sh rule' <<< "$OUT") $(grep -c 'launch.sh launch' <<< "$OUT")" "PARKED 0 1"
pk plan_amend; : > "$TP/plan.amend"; frame; a=$(sed -n 's/^  next  *launch[.]sh \([a-z]*\).*/\1/p' <<< "$OUT"); rm "$TP/plan.amend"; frame
is "a plan handed back is planning's to amend first; once it has converged again, the next step is a launch" "${a:-none} $(sed -n 's/^  next  *launch[.]sh \([a-z]*\).*/\1/p' <<< "$OUT")" "none launch"
pk blocked 1; frame; is "an answered park stops nothing" "$(state_is)" LIMIT_WAIT
mtopic b; led 900 launch -; led 890 start_check -; led 800 slice_done s1; led 700 slice_done s2; led 600 final_gate - result=green; led 560 await_approval - remote=none
frame; is "final gates green, the topic waits for the owner's approval" "$(state_is)" AWAITING_APPROVAL
is "the landing's steps say so" "$(sed -n 's/^  landing  *\(align.*\)/\1/p' <<< "$OUT")" "align✓ final✓ approval▶ landed○"
is "and the wait for the approval is down time" "$(sed -n 's/^  topic  *work \([^ ]*\) · down \([^,]*\),.*/\1 \2/p' <<< "$OUT")" "5m 9m"
pk land_refused; frame; is "a park after the approval is the park" "$(state_is)" PARKED
rm "$TP/delivery/park"; : > "$TP/delivery/approved"; frame; is "approved, with nothing to land it, it stands between steps" "$(state_is)" BETWEEN_STEPS
driven; led 60 landed - "target=$C2"; frame; is "landed, it is landed while its supervisor still cleans up" "$(state_is)" LANDED
mtopic g; led 50 final_gate - result=red; led 40 final_gate - result=repaired; led 30 final_gate - result=green; led 25 await_approval -; m=$(bash "$LAUNCH" status "$TP" --land 2> /dev/null | grep -c 'after one repair')
led 20 adopt -; run bash "$LAUNCH" status "$TP" --land; is "status --land hides a stale approval after adopt in the same generation" "$RC $(grep -c 'not waiting for approval' <<< "$OUT")" "0 1"
led 15 final_gate - result=green; led 10 await_approval -; m+=$(bash "$LAUNCH" status "$TP" --land 2> /dev/null | grep -c 'after one repair')
mtopic v; led 50 final_gate - result=red; led 40 final_gate - result=repaired; led 30 redo s1; led 20 final_gate - result=green; led 10 await_approval -; m+=$(bash "$LAUNCH" status "$TP" --land 2> /dev/null | grep -c 'after one repair')
is "the approval report says the final gates were repaired of the green the repair led to, not of a later one, nor of one once slices are done again" "$m" "100"
mtopic n; led 10 await_approval -; mkdir -p "$TP/delivery/rulings"; for i in 10 2; do printf 'park: 1.%s\nscope: slice\n\nruling %s\n' "$i" "$i" > "$TP/delivery/rulings/s1.$i.md"; done
run bash "$LAUNCH" status "$TP" --land; is "the approval report lists each slice's rulings in the order they were given, 2 before 10" "$(grep -o 's1\.[0-9]*\.md' <<< "$OUT" | tr '\n' ' ')" "s1.2.md s1.10.md "
# redo renewal boundary fixtures: pre-slice landing rows, slice=- rulings, topic.* ruled on a redone slice, sfirst reset after insert-before, and cur=next_one after dropped slice
mtopic redo1
mkdir -p "$TP/delivery/sessions/land-reviewer-1/findings" "$TP/delivery/rulings"
printf 'class: note\ntitle: old land note\n\nbody\n' > "$TP/delivery/sessions/land-reviewer-1/findings/1.md"
printf 'park: 1.1\nscope: slice\n\nold land conflict\n' > "$TP/delivery/rulings/land.1.md"
printf 'park: 1.2\nscope: topic\n\ntopic rule from s2\n' > "$TP/delivery/rulings/topic.1.md"
led 90 launch -; led 85 start_check -; led 80 slice_done s1
led 75 review land round=1 verdict=conforms dir=land-reviewer-1 head=x; led 70 ruling - file=land.1.md scope=slice
led 60 session s2 role=implementer dir=s2-implementer-1 how=start input=implement attempt=1 outcome=running
led 55 ruling s2 file=topic.1.md scope=topic; led 50 slice_done s2; led 40 redo s2
led 30 slice_done s2; led 10 await_approval -
run bash "$LAUNCH" status "$TP" --land
is "redo drops earlier land rows and slice=- rulings while keeping topic.* ruled on the redone slice" \
  "$(grep -c 'old land note' <<< "$OUT") $(grep -c 'land\.1\.md' <<< "$OUT") $(grep -c 'topic\.1\.md' <<< "$OUT")" "0 0 1"
mtopic redo2; printf 's1\ns1b\ns2\n' > "$TP/plan/order"; cp "$TP/plan/slices/s1.md" "$TP/plan/slices/s1b.md"
mkdir -p "$TP/delivery/sessions/s1b-reviewer-1/findings"
printf 'class: note\ntitle: kept s1b note\n\nbody\n' > "$TP/delivery/sessions/s1b-reviewer-1/findings/1.md"
for i in 1 2 3 4 5 6; do led $((200 - i)) launch -; done
led 190 start_check -; led 180 slice_done s1
for i in 1 2 3; do led $((170 - i)) launch -; done
led 160 session s2 role=implementer dir=s2-implementer-1 how=start input=implement attempt=1 outcome=running
led 150 commit s2 commit=c2a; led 145 slice_done s2; led 140 redo s2
led 130 session s1b role=implementer dir=s1b-implementer-1 how=start input=implement attempt=1 outcome=running
led 125 commit s1b commit=c1b; led 120 review s1b round=1 verdict=conforms dir=s1b-reviewer-1 head=x; led 115 slice_done s1b
led 110 session s2 role=implementer dir=s2-implementer-2 how=start input=implement attempt=1 outcome=running
led 105 commit s2 commit=c2b; led 100 slice_done s2; led 90 redo s2
led 80 session s2 role=implementer dir=s2-implementer-3 how=start input=implement attempt=1 outcome=running
led 75 commit s2 commit=c2c; led 70 slice_done s2; led 10 await_approval -
F_R2=$(bash -c '. "$1/lib.sh"; TOPIC="$2"; fold_ledger | sed -n "s/^done=//p"' _ "$HERE" "$TP")
S_R2=$(bash "$LAUNCH" status "$TP" --slices); L_R2=$(bash "$LAUNCH" status "$TP" --land 2> /dev/null)
is "a second redo after inserting a slice before it keeps the inserted slice across fold, tally and land report" \
  "$F_R2 | $(awk '$1 == "s1b" { print $2, $3 }' <<< "$S_R2") | $(grep -c 'kept s1b note' <<< "$L_R2")" "s1 s1b s2 | done 1/2 | 1"
mtopic redo3; printf 's1\ns2a\n' > "$TP/plan/order"; cp "$TP/plan/slices/s1.md" "$TP/plan/slices/s2a.md"
led 900 launch -; led 890 start_check -; led 800 slice_done s1; led 750 slice_done s2; led 600 redo s2
led 600 park - reason=plan_amend step=- amend; led 300 unpark - reason=plan_amend id=1.1
led 200 session s2a role=implementer dir=s2a-implementer-1 how=start input=implement attempt=1 outcome=running; led 100 slice_done s2a
run bash "$LAUNCH" status "$TP" --slices
is "after redo drops a slice from plan/order, subsequent - rows attribute wait time to the next slice" \
  "$(awk '$1 == "s2a" { print $NF }' <<< "$OUT")" "5m"
mtopic f; driven; led 900 launch -; led 890 start_check -; begin 880
led 700 session s1 role=implementer dir=s1-implementer-1 how=start outcome=done reason= waited=0
led 690 session s1 role=reviewer dir=s1-reviewer-1 how=start input=review attempt=1 outcome=running
frame; is "a slice under its first review: the checks it needed are passed" "$(sed -n 's/^  steps  *\(.*\) · reviews.*/\1/p' <<< "$OUT")" "implement✓ gates✓ review▶ fix○"
led 600 session s1 role=reviewer dir=s1-reviewer-1 how=start outcome=done reason= waited=0
led 600 review s1 round=1 verdict=findings dir=s1-reviewer-1 head=x
led 590 session s1 role=implementer dir=s1-implementer-1 how=continue input=fix outcome=running
frame; is "a slice whose review found what to fix, fixing it" "$(sed -n 's/^  slices  *//p' <<< "$OUT") | $(sed -n 's/^  steps  *\(.*\) · reviews.*/\1/p' <<< "$OUT")" \
  "s1▶ s2○ (0 done · 1 under way · 1 to do) | implement✓ gates✓ review○ fix▶"
mtopic c; led 300 launch -; sh -c 'exit 0' & GONE=$!; wait "$GONE"
printf 'pid=%s\nt=1\nrepeats=0\ncrashes=3\nstopped=crashes\n' "$GONE" > "$TP/delivery/supervisor"
frame; is "a conductor that kept crashing is stopped" "$(state_is)" BROKEN

# the clocks: a slice whose implementer waited out a quota limit 10 minutes, then parked 2 hours
mtopic d; led 14400 launch -; led 14340 start_check -
begin 14280; led 12000 launch -; led 12000 session s1 role=implementer dir=s1-implementer-1 how=wait outcome=running
led 10680 session s1 role=implementer dir=s1-implementer-1 how=wait outcome=done reason= waited=600
led 10680 park s1 reason=blocked step=implement "which one"
led 3480 launch -; led 3480 ruling s1 file=s1.1.md scope=slice; led 3480 unpark s1 reason=blocked id=1.1
led 3480 session s1 role=reviewer dir=s1-reviewer-1 how=start input=review attempt=1 outcome=running
led 3000 session s1 role=reviewer dir=s1-reviewer-1 how=start outcome=done reason= waited=0
led 3000 review s1 round=1 verdict=conforms dir=s1-reviewer-1 head=x; led 3000 slice_done s1
frame
is "the topic works for what it ran, apart from the park and the wait, both shown; nothing drives it, so its clocks stand still" \
  "$(sed -n 's/^  topic  *work \([^ ]*\) · down \([^,]*\),.*/\1 \2/p' <<< "$OUT")" "1h00m 2h10m"
run bash "$LAUNCH" status "$TP" --slices
is "so does each slice, with its fresh sessions" "$(awk '$1 == "s1" { print $4, $(NF - 1), $NF }' <<< "$OUT")" "2 58m 2h10m"
run bash "$LAUNCH" status "$TP" --rounds
is "every step with its clock: a step taken up after a restart once, from its start" \
  "$(grep -c ' implement  ' <<< "$OUT") $(sed -n 's/.* implement  *s1-implementer-1  *\([^ ]*\)  .*/\1/p' <<< "$OUT")" "1 1h00m"
is "and a park with its length and the ruling that ended it" "$(sed -n 's/.* parked  *blocked  *\([^ ]*\)  ruled: s1.1.md$/\1/p' <<< "$OUT")" "2h00m"
mtopic u; led 7200 launch -; led 7190 start_check -; led 7180 slice_done s1; led 7170 slice_done s2; led 3600 await_approval -; led 1800 launch -
run bash "$LAUNCH" status "$TP" --rounds; is "a launch while the topic waits for approval ends no wait" "$(grep -c 'still waiting' <<< "$OUT")" 1
run bash "$LAUNCH" status "$TP" --slices; is "and its time stands as waiting, not as work" "$(awk '$1 == "land" { print $(NF - 1), $NF }' <<< "$OUT")" "0m 1h00m"
# slices done again: s1 done, s2 parked; 10 minutes on, both again from s1, launched 100 seconds later. In the second topic the second s1 is still under way
again() { mtopic "$1"; led 6000 launch -; led 6000 start_check -; begin 6000; led 5400 slice_done s1
  led 5400 session s2 role=implementer dir=s2-implementer-1 how=start input=implement attempt=1 outcome=running; led 4800 park s2 reason=blocked step=implement "which one"
  led 4200 redo s1; led 4100 launch -; led 4100 unpark s1 reason=blocked id=1.1; led 4100 session s1 role=implementer dir=s1-implementer-2 how=start input=implement attempt=1 outcome=running; }
again i; led 3000 slice_done s1; led 3000 session s2 role=implementer dir=s2-implementer-2 how=start input=implement attempt=1 outcome=running; led 1800 slice_done s2
for g in "5000 60" "3500 120"; do printf '%s\tslice.x\t0\t%s\tb\th\th\t1\t1\tc\tl\tf\n' "$((NOWT - ${g% *}))" "${g#* }"; done > "$TP/delivery/gates.tsv"   # a gate in the first s2, one in the second s1
run bash "$LAUNCH" status "$TP" --slices
is "a slice done again worked while it was the one under way, each time: what another slice ran, gated or stood still for in between is that slice's" \
  "$(awk '$1 == "s1" || $1 == "s2" { printf "%s %s %s %s ", $1, $(NF - 2), $(NF - 1), $NF }' <<< "$OUT")" "s1 2m 28m 1m s2 1m 30m 10m "
again j; own=$(bash -c '. "$1/lib.sh"; tally "$2" "$3"' _ "$HERE" "$TP" "$NOWT" | awk -F'\t' '$1 ~ /^s[12]$/ { printf "%s %d %d ", $1, $14, $5 }'); frame   # the seconds each was under way, and parked
is "and while the earlier one runs again, the clock that goes on is its own; the topic's reads to its latest moment" "$own$(sed -n 's/^  topic  *work \([^ ]*\) .*/\1/p' <<< "$OUT")" "s1 4800 100 s2 1200 600 20m"
mtopic x; led 600 launch -; led 300 launch -; frame; is "a topic only launched, nothing driving it, stands still at its last start" "$(sed -n 's/^  topic  *work \([^ ]*\) .*/\1/p' <<< "$OUT")" "5m"
mtopic e; driven; led 900 launch -; led 890 start_check -; begin 880
for i in 1 2; do led 700 session s1 role=implementer dir=s1-implementer-1 how=continue input=repair outcome=running; done
led 600 launch -; led 500 session s1 role=implementer dir=s1-implementer-1 how=continue input=repair outcome=running
frame; is "repairs count from the conductor's start, as its limit does" "$(sed -n 's/^  repairs  *\([0-9]* of [0-9]*\).*/\1/p' <<< "$OUT")" "1 of 2"
mtopic h; led 900 launch -; led 890 start_check -; begin 880; led 870 session s1 role=implementer dir=s1-implementer-1 how=start outcome=overloaded reason= waited=0
led 870 park s1 reason=overloaded step=implement held; pk overloaded; frame; is "a step handed back is still under way while it is parked" "$(sed -n 's/^  steps  *\(.*\) · reviews.*/\1/p' <<< "$OUT")" "implement▶ gates○ review○ fix○"
led 600 launch -; led 600 unpark s1 reason=overloaded id=1.1; led 600 session s1 role=implementer dir=s1-implementer-1 how=wait outcome=running; led 500 session s1 role=implementer dir=s1-implementer-1 how=wait outcome=done reason= waited=0
run bash "$LAUNCH" status "$TP" --rounds; is "and one step, taken up after the restart" "$(grep -c ' implement' <<< "$OUT")" 1
mtopic k; driven; led 900 launch -; led 890 start_check -; begin 880; led 700 launch -; led 700 redo s1 from=x kept=y; led 690 launch -
frame; is "a step left running before a redo is not the one under way" "$(state_is) $(grep -c implementing <<< "$OUT")" "RUNNING 0"

# the layout: a frame with a long detail, a wide screen and a live session
mtopic w; driven; led 100 launch -; begin 90; ses s1-implementer-1 running $((NOWT - 1500)) $((NOWT - 720))
mkdir -p "$TP/delivery/sessions/s1-reviewer-1"      # a session whose pane is gone
printf 'state=running\nrole=reviewer\nname=m-w-s1-reviewer-1\nsocket=/tmp/x\npane_pid=%s\npane_start=1\nserver_pid=%s\nserver_start=1\n' "$GONE" "$GONE" > "$TP/delivery/sessions/s1-reviewer-1/session.kv"
pk blocked 0 "$(printf 'the implementer cannot decide %.0s' $(seq 1 30))"; printf '%0220d\n' 7 > "$TP/delivery/park.screen"
frame
fits "$OUT" && ok "every line keeps to 74 columns, but the command that attaches to a session" || no "every line keeps to 74 columns, but the command that attaches to a session"
is "which is whole, and the detail cut short points at all of it" "$(grep -c "attach -r -t '=m-w-s1-implementer-1'" <<< "$OUT") $(grep -c 'launch.sh status .* --park' <<< "$OUT")" "1 1"
is "a session whose pane is gone offers nothing to attach to" "$(grep -c "=m-w-s1-reviewer-1'" <<< "$OUT")" 0
is "the clocks of the one at work: quiet since it last moved, its step since it began" \
  "$(sed -n 's/^  idle  *\([^ ]*\) of.*/\1/p' <<< "$OUT") $(sed -n 's/^  step  *\([^ ]*\) of.*/\1/p' <<< "$OUT")" "12m 25m"
[[ $OUT != *$'\033'* ]] && ok "a frame that is piped has no colour" || no "a frame that is piped has no colour"
# a quiet run draws the same bytes: two frames 20 seconds apart within one minute of a moved clock
off=$(( ( $(/bin/date +%s) / 60 + 1) * 60 + 10 - $(/bin/date +%s) )); echo "$off" > "$T/clock"; NOWT=$(( $(/bin/date +%s) + off ))
mtopic q; driven; led 730 launch -; led 720 start_check -; begin 600; ses s1-implementer-1 running $((NOWT - 600))
PATH="$T/bin:$PATH" frame; F1=$OUT
echo $((off + 20)) > "$T/clock"; PATH="$T/bin:$PATH" frame
is "two frames of a quiet run, 20 seconds apart, are the same bytes" "$OUT" "$F1"
# the loop, with now standing still and every pass counted by its sleep: a
# pass that begins after a change has drawn it before the next one sleeps
mkdir -p "$T/mbin"; : > "$T/passes"
printf '#!/bin/sh\necho pass >> "%s/passes"\nexec /bin/sleep 0.2\n' "$T" > "$T/mbin/sleep"
printf '#!/bin/sh\nif [ "$#" -eq 1 ] && [ "$1" = +%%s ]; then echo %s; else exec /bin/date "$@"; fi\n' "$NOWT" > "$T/mbin/date"
chmod +x "$T/mbin/sleep" "$T/mbin/date"
passes() { local n i; n=$(( $(grep -c . "$T/passes") + $1 )); for ((i = 0; i < 600; i++)); do [ "$(grep -c . "$T/passes")" -lt "$n" ] || return 0; /bin/sleep 0.1; done; }   # <n>: until n more passes end, a minute at most
PATH="$T/mbin:$PATH" bash "$MON" "$TP" > "$T/loop.out" 2>&1 & LOOP=$!
passes 2; is "the panel is drawn once while nothing changes" "$(grep -c '^delivery · ' "$T/loop.out")" 1
led 0 slice_done s1; passes 2; is "and again when something does" "$(grep -c '^delivery · ' "$T/loop.out")" 2
kill "$LOOP" 2>/dev/null; wait "$LOOP" 2>/dev/null
tmux -L "$SOCK" new-session -d -s tall -x 74 -y 12 "env PATH='$T/bin:$PATH' bash '$MON' '$TP'"
for ((i = 0; i < 600; i++)); do tmux -L "$SOCK" capture-pane -p -t tall | grep -q 'lines more below' && break; /bin/sleep 0.1; done   # its first frame, a minute at most
is "on a terminal shorter than the frame, the frame is cut to it, and nothing scrolls away" \
  "$(tmux -L "$SOCK" display -p -t tall '#{history_size}') $(tmux -L "$SOCK" capture-pane -p -t tall | grep -c 'lines more below')" "0 1"
tmux -L "$SOCK" kill-session -t tall

# launch.sh wait: back when the topic needs someone, or when a slice was done
bounded() { # <seconds> <command>...: OUT and RC of the command, which is killed if it outlives the bound
  local n=$(($1 * 10)) p; shift; "$@" > "$T/bounded.out" 2>&1 & p=$!
  while [ "$n" -gt 0 ] && kill -0 "$p" 2>/dev/null; do /bin/sleep 0.1; n=$((n - 1)); done
  kill "$p" 2>/dev/null; wait "$p"; RC=$?; OUT=$(cat "$T/bounded.out")
}
mtopic y; led 100 launch -; pk blocked; PATH="$T/bin:$PATH" bounded 20 bash "$LAUNCH" wait "$TP"
is "wait on a parked topic is back at once, with its state" "$RC $(state_is)" "0 PARKED"
mtopic z; driven; led 100 launch -; led 90 start_check -; begin 80
(/bin/sleep 2; led 0 slice_done s1) & PATH="$T/bin:$PATH" bounded 20 bash "$LAUNCH" wait "$TP"
is "on a running one, it is back when a slice is done, and says it still runs" "$RC $(state_is) $(sed -n 's/^slices_done=//p' <<< "$OUT")" "0 RUNNING 1"
(/bin/sleep 2; pk blocked) & PATH="$T/bin:$PATH" bounded 20 bash "$LAUNCH" wait "$TP"
is "and when it parks while it waits" "$RC $(state_is)" "0 PARKED"

fi; section_end
echo "summary: $PASS passed, $FAIL failed"
section_ended && [ "$FAIL" -eq 0 ]
