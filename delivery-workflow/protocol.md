# delivery — protocol

Delivery turns a plan the owner signed into reviewed commits on a topic
branch, and lands them on the target branch once he approves. A conductor
drives it: it starts the agent sessions through `runner/`, checks what they
leave, and appends every step to a ledger. Everything this stage writes lives
in `<topic>/delivery/`; the files it shares with planning are
`contract/PLAN.md`'s.

## Commands

`launch.sh <command> <topic>`:

| command | what it does |
|---|---|
| `launch [--adopt] [--in-place]` | checks, makes the topic checkout the first time, and starts the supervisor, which runs the conductor; returns at once. A park is answered here: one whose reason needs the owner (the table below) resumes only with his ruling on that park. `--adopt` moves the topic's checkout of the workflow to the version of the checkout `launch.sh` runs from, as `contract/PLAN.md` allows; `--in-place` runs the workflow where it is, for its self-check |
| `stop` | the conductor parks before its next step; a session at work finishes its step, and the next launch takes it up. On a parked topic it ends the repeated notices |
| `rule [--topic] [--accept] [--pilot] --text <words> \| --file <file>` | the owner's ruling on the current park; a second ruling on the same park, before the launch, replaces the first; `--topic` makes it bind every slice from here on; `--accept`, on a second review that still blocks, accepts what it finds, and on `land_conflict` ends the rebase as its session left it; `--pilot` marks a ruling the pilot made itself. While the topic waits for approval it refuses the approval: the conductor hands the plan back with the ruling as what must change |
| `amend --text <words> \| --file <file>` | the owner hands the plan back, in his words: a running topic at its next step, the step that runs finishing first; a topic that is not running at the next `launch`, which needs no ruling then for the park it was in. Any earlier approval is withdrawn |
| `redo --from <slice> --text <words> \| --file <file>` | the owner has the slices from that one on done again; refused while the topic runs. The next launch, before anything else, sets the topic branch back to where the slice before it ended, keeps what it held, until the topic lands, under a ref that `notes.md` names with his words, removes those slices' and any final-gate repair's sections from `notes.md`, renames their progress files with the ref's last part, ends their sessions, and does those slices again under the plan as it is: what was recorded for them (slice rulings, review notes, accepted findings, unreviewed fixes, landing records) counts no more, while topic-wide rulings stay, and no ruling given before answers their parks. Any earlier approval is withdrawn |
| `ack` | someone is on it: the next repeated notice is held |
| `land` | approves the landing; refused unless the last complete ledger row but a conductor's start asks for approval, no hand-back or redo is pending, and the plan is the one in `plan.converged` |
| `status [--slices \| --rounds \| --park \| --land \| --roles]` | where the topic stands: one frame of the monitor; `--slices`: each stretch of the run (the start, every slice, the landing) with its working and down time, its time in gates, its fresh sessions, repairs, fixes and reviews; `--rounds`: every step in the order it ran, with its clock and how it ended; `--park`: the park in full, with the screen it was left on; `--roles`: read-only preview of each role's effective backend, model and effort (running snapshot vs next launch when `topic.kv` differs, per-slice same-model warnings, and any live session whose config differs); `--land`: what to read before approving: the commits and where they land, the final gates, what the plan leaves to the owner before landing, the rebases, anchors that changed on the target, the reviews' notes, fixes not reviewed again, commits adopted from outside, the rulings (the pilot's marked), and what the implementers declared |
| `wait` | comes back when the topic needs someone (it parked, waits for approval, landed, broke, or nothing drives it) or when a slice was done; prints `state=`, the monitor's first line, and `slices_done=` |

`launch` refuses at the terminal, before any session is spent and before it
changes anything, so a refused launch leaves a park and its repeated notice
as they were: a tool missing; a role's backend that cannot start a session
on this machine (`runner/run.sh ready`); `topic.kv` not valid for delivery
(`plan_check.sh topic`); a plan that is not the one in `plan.converged`;
`plan.amend` waiting for planning; a rules file that does not exist; a path
where the checkout goes that is not this repository's checkout of the topic
branch; a topic branch that holds commits the target does not, before this
run recorded any; a park that needs a ruling and has none, unless the owner
handed the plan back; with `--adopt`, a session of the topic still alive, or
`launch.sh` run from the topic's own checkout of the workflow. It prints the
backend, model and effort each role runs on, says when the reviewer shares the
implementer's, sends a test notice, and copies `topic.kv` to
`delivery/topic.kv`: the run reads only that copy. Once the run is started,
it prints the line that opens the topic's panel (`monitor.sh`).

## Branch and checkouts

The topic is delivered on its own branch, in a checkout of the product
repository beside it (`<repo>-<topic>` unless `topic.kv` sets `checkout`).
The first launch makes both from the target. The workflow runs from the
topic's own checkout of it (`contract/workflow.sh`), which nobody commits on,
made when the topic started or at the first launch and fixed at that commit:
before each slice the conductor checks it is still there and unchanged, else
it parks `workflow_changed`, which `launch --adopt` answers. Checks that must see only committed content (the
final gates, a gate record made for a commit that is not the tip) run in a
temporary checkout, `<repo>-<topic>-check`, removed after.

## A run

**The start check**, once: the project's `prepare` command, if any, in the
topic checkout; `anchor.sh check` at the commit the topic starts from (a
changed or missing anchor hands the plan back); the slice gates on that
commit, which must be green before any change.

**Each slice**, in the plan's order:

1. The implementer, a fresh session, gets the slice, `context.md`,
   `invariants.md`, the rules file, the commit-message rules, the project's
   limits, the gate command,
   the notes earlier slices left, and the rulings that bind the slice
   (`prompts/implement.md`). It makes the slice's commits, runs the slice
   gates after each, and answers `done`, `blocked` (with a question for the
   owner) or `plan_amend` (with why the plan cannot be followed).
2. The conductor checks its work: at least one commit; the branch checked
   out; each commit message matching `commit.subject_regex`, carrying
   `commit.trailers`, free of `commit.forbid_trailers`, and naming none of
   the plan's slices; every slice gate green on every commit (a missing
   record is made: at the tip in place, before it in a temporary checkout);
   the checkout clean. What fails goes back to the implementer's session
   (`prompts/repair.md`), twice at most. Fewer commits than the slice lists:
   the implementer is asked once (`prompts/count.md`).
3. A reviewer, a fresh session, reviews the slice (`prompts/review.md`), with
   its active rulings and prior/redo notes (`delivery/notes.md`).
   Blocking findings go back to the implementer (`prompts/fix.md`); a second
   fresh reviewer judges the fix (`prompts/rereview.md`); still blocking, the
   topic parks, and the owner accepts what is left or says what to do: the
   implementer then fixes as he says (`prompts/fix.md` with `ruling.md`)
   and a fresh reviewer judges again. Findings of class `rule` alone go back
   once to fix the rule breach and are not reviewed again; `note` findings
   stay in the review and appear in the landing report without starting a fix.
4. The slice is done: its commits are recorded, the implementer's session
   ends, its notes join `delivery/notes.md`. A reviewer's session ends as
   soon as its verdict is recorded.

The implementer's session is kept through its slice: repairs, fixes and a
ruling go to it. When it is gone, a fresh one inherits its notes, gets the
slice's prompt with that message after it, and goes on from the commits already
made and from `delivery/progress/<slice>.md`, the progress each session of the
slice keeps.

**The landing.** The topic is aligned with the target: the target, or its
upstream when that is ahead (read with a 30-second `fetch`; diverged, the
topic parks). If the target moved, the branch is rebased onto it. Without
conflicts nothing is reviewed again. With conflicts, the rebase is aborted
and done as a slice is, with prompts of its own and the landing's active
rulings: a session rebases, keeping
every commit, subject and order (`prompts/rebase.md`); a reviewer reads
`git range-diff` of what the resolution changed (`prompts/rebase-review.md`);
a fix is folded into the commit it changes (`prompts/rebase-fix.md`); the
second reviewer reads what the fix changed (`prompts/rebase-rereview.md`).
Its question, or a rebase that lost a commit, a subject or their order, parks
`land_conflict`; a second review that still blocks parks `rebase_findings`.
After a rebase, anchors the target changed are listed for the owner.
The final gates run on the last commit; red, they are repaired once in commits
checked and reviewed as a slice's are (`prompts/final.md`), and red again hands
the plan back. Green: the topic waits for approval, an earlier one that no
longer holds withdrawn, and the owner is told.
What the plan leaves to him before landing (`## Before landing` in its
`context.md`) he does now, on the topic branch.

**After `land`**, the target is read again. Moved, the topic is aligned
again, at most twice; a rebase that needed a session, or newly changed
anchors, go back to the owner for approval, and the rest lands without
asking again. The target is fast-forwarded in the checkout that has it
checked out, or, with none, its branch is moved, fast-forward only. Then
what the topic made is removed, with git's own refusals kept and named: the
leftovers, the topic checkout, the topic branch and each of the plan's
review checkouts that still stands detached at its pin. What a redo set
aside goes too. The topic's own checkout of the workflow stays, for `status`
and the topic's report are still run from it; `git worktree remove` takes it
away once they are. Pushing is the owner's.

**Taken up again.** Every step is in the ledger when it begins and when it
ends, under its key. A conductor started again (after a crash, a park, a
stop) first takes up a step left open, as the runner's record of its session
shows it: one at work it waits on, one that ended it takes as it ended, one
never sent it sends with the input made for it. The other steps it finds by
their keys: done, the result is used; failed, a fresh session is given the
input first sent. Nothing is sent twice, nor made twice, and a conductor
stopped at any row ends where one never stopped would.

A rebase no session has worked on is the conductor's own: taken up again, one
stopped on its conflict is aborted and done again, and a branch rebased onto
its `onto` with every commit and subject kept is taken as its result.

**After an amendment.** When the plan comes back amended while a slice is
under way, what was recorded for that slice was judged against the plan
before: its implementer is told why the plan went back and brings its
commits in line with the slice as it reads now (`prompts/amended.md`), the
checks run again, and the review starts again from the first round.

**A branch changed from outside.** Before each slice and before the
landing, the topic branch must be where the ledger left it (during a rebase,
where its own last step left it). If not, the topic parks with what changed,
was added or is gone. The owner puts it back or leaves it to be adopted, and rules which: adopted when `git range-diff --creation-factor=100`
pairs every commit the ledger recorded with one on the branch (a commit
pairs with one that differs from it by less than its own size, as when the
owner resolved a conflict in it); on a new base the anchors are checked; the slice gates run over the topic's commits; an approval already
given is withdrawn. The commits he changed or added are not reviewed: they
are his, and the landing report lists them.

## Gates

`gate.sh <topic> slice <checkout> [<base>] [--pristine]` runs the slice
gates on HEAD (on `<base>..HEAD` when given), and `gate.sh <topic> final
<checkout> <base> [--pristine]` the final gates on `<base>..HEAD`, as
`contract/PLAN.md` says gates run. The first red stops the run. A gate
already recorded green on the commit, with the command declared now, does
not run again. Every run is a row of `delivery/gates.tsv`, its log under
`delivery/gates/`, the log's first line the command.

A record makes a gate green on commit X when its exit code is 0, HEAD was X
before and after, the checkout was clean before and after, and its command is
the one `topic.kv` declares. Clean: nothing tracked changed or staged, and
every untracked path listed in `delivery/leftovers`. That list holds what the
`prepare` command and the gates leave in a checkout that held only committed
content (`--pristine`); it is not written into git's ignore files, which all
checkouts of a repository share. A final gate is green only by a run in the
temporary checkout, which holds the commit and nothing else: a checkout that
work was done in can be clean and hold more, in the files git ignores, so a
final gate passed there is a trial and the conductor runs it again.

## Reviews

A review classes each finding `blocking`, `rule` or `note`, the first that
fits (`prompts/findings-form.md`): an owner ruling comes first, then any
bounded blocking rule the plan states within its scope (never excusing
crashes, corrupted state, refusing sound supported-use inputs, explicit
security/permission/isolation/data-integrity/recovery requirements, `rule`
findings, or invalid tests), then the default classes. Blocking: behaviour,
correctness, conformance to the plan, a missing test where existing tests and
gates still pass on a broken implementation for an assigned slice requirement,
a behavioural blocking defect fixed in the review, or a removed/vacuous test,
or a duplicate of something the repository has, grounded in supported use (a
named command, caller, file or plan clause) or declared security, permission,
isolation, data-integrity or recovery requirements within the trust and
ownership boundaries of `prompts/findings-form.md`. Rule: a written rule of
the project's rules file, quoted, or a text the change left stating as current
a rule, a value or a name it replaced or removed. Note: anything else. The
verdict follows the findings: `findings` when one blocks, else `conforms`;
`plan_amend` when the plan must change. A finding whose result line and file
disagree, or that has only one of the two, counts as blocking. A reviewer runs
in the topic checkout with no OS write sandbox: read-only review is enforced
by its prompt and by the conductor's before/after git check
(`reviewer_changed_code`), not by OS permissions.

## Parks

A park stops the topic until the owner acts. It is written to
`delivery/park`, appended to the ledger, and sent as a notice; the supervisor
repeats the notice while nobody answers.

| reason | what happened | what the owner does |
|---|---|---|
| `blocked` | the implementer needs a decision: its `question.md` | `rule`, then `launch`; the same session goes on with the ruling |
| `review_findings`, `rebase_findings` | a second review of a slice, of the final gates' repair or of the landing's rebase, still finds blocking problems | `rule --accept`: it is done as it is, and the landing report lists what was accepted; or `rule` with what to do: the implementer fixes as it says, or hands the plan back for a redesign, and a fresh reviewer judges again; for the rebase, also: rebase yourself and `rule` to adopt it; then `launch` |
| `plan_amend` | the plan must change: `plan.amend` says why (`cause` implementer, reviewer, anchor, final_gate when it is red again after its repair, or owner when he handed it back or refused the approval) | planning amends and converges the plan; then `launch`. A final gate red for a cause outside the topic: put it right, `rule`, `launch`; the plan is not handed back and the landing starts again from aligning |
| `checks_failed` | the implementer's work still fails its checks after two repairs | read the logs and put the cause right; `launch` again |
| `gates_red_at_start`, `start_refused` | the start checks fail before any change | fix the cause outside the topic; `launch` |
| `prepare_failed` | the prepare command, or recording what it left, fails at start, while checking a slice commit, or at final gates | read the named prepare.log; fix the cause outside the topic; `launch` |
| `sessions_failed` | three fresh sessions in a row failed, or the kept implementer failed a follow-up step | read the saved screen and pane log; `launch` |
| `overloaded`, `operator`, `limit_unknown` | the runner handed a step back; its session is kept | wait, or finish what you were typing; `launch` (on a second hand-back of the same step for the same cause other than `operator`, `runner/run.sh stop <session>` before `launch` retries it in a fresh session) |
| `operator_stop` | `launch.sh stop` | `launch` |
| `branch_moved` | the topic branch is not where the ledger left it | put it back or leave it to be adopted, and `rule` which; `launch` |
| `adopt_mismatch`, `gates_red_after_adopt` | the branch cannot be adopted as it is | put it in order; `launch` |
| `workflow_changed` | the workflow's checkout moved or changed | `launch --adopt` |
| `target_diverged` | the target and its upstream diverged | put the target in order; `launch` |
| `land_conflict` | the rebase session asks the owner (its `question.md`), or its rebase lost a commit, a subject or their order | `rule`, then `launch`: the same session goes on as it says; `rule --accept`: the rebase ends as the session left it; or rebase yourself and `rule` to adopt the branch |
| `reviewer_changed_code` | a reviewer wrote to the checkout | put the checkout back; `launch` |
| `session_unreadable` | the runner refused a step or left no outcome, or a result's status is not one the step knows | read the session's log, `delivery/sessions/<session>.log`; `launch` |
| `anchors_unreadable`, `target_unreadable`, `checkout_failed` | the anchors could not be checked, the target branch read, or the temporary checkout made | put right the cause the notice names; `launch` |
| `land_refused` | git refused to fast-forward the target: `delivery/land.log` | put the target's checkout in order; `launch` |

## Supervision

`supervise.sh` runs the conductor. A crash starts it again after 5 seconds;
the third stops and sends a notice. After a park it repeats the park's notice
every 45 minutes, six times, then once more to say it stops; an `ack` since
the last notice holds the next one. A plan handed back (`plan_amend`) is
planning's to answer: a repeat waits while something under `plan/` changed
since the last look, and comes once planning has been still for an
interval. `delivery/supervisor` holds its pid,
when it started, how many repeats it sent and how many crashes it saw, and
`stopped=crashes` once it gave up.

## Watching a run

`monitor.sh <topic>` is the topic's panel, drawn by the runner's panel
library and read-only: it reads the topic's files, the runner's records of
the topic's sessions and of the machine, and the topic branch through git.
From the top: the one state that wants the owner's eyes, and under a park
its reason, its detail, the screen it was left on and the command that
answers it (`status --land` when the topic waits for approval); the
repository and branches; every slice with its mark, and the steps of the
one under way (implement, gates, review, fix) or of the landing; the live
sessions, each with a read-only attach command; the clocks, each against the
limit that ends it (a session's quiet time and its step's time, the attempt
and the repairs) and the slice's and the topic's working and down time; the
ledger's last 8 rows; the supervisor and where notices go. Down time is the
time the run stood waiting for the owner's answer to a park, for a quota
limit to lift, or for his approval; while nothing drives a run, its clocks
stand still.

`monitor.sh <topic> --once` prints one frame, whose first line is for a
program: `state=` one of `NOT_STARTED`, `RUNNING`, `BETWEEN_STEPS` (nothing
drives it, nothing stopped it), `PARKED` (with `reason=`), `LIMIT_WAIT`,
`AWAITING_APPROVAL`, `LANDED`, `BROKEN` (the supervisor gave up after its
crashes).

## What a program reads

| file | what |
|---|---|
| `ledger.tsv` | one row per line, appended only by the conductor: `t`, `kind`, `slice` (`-` for none), `sha` (the topic branch's tip), `plan` (the plan hash), then `key=value` fields; free text only in the last field. Kinds: `launch` (a conductor started: its counts of attempts and repairs start again), `start_check`, `session` (`role`, `dir`, `how`, and on every row `op`, the step's key: its kind, then what makes it the one, as `fix:<review dir>`, `review:<redos and amendments so far>.<round>` or `repair:<n>`; where the step begins `input`, what it is: `implement`, `review`, `rereview`, `repair`, `fix`, `ruled`, `count`, `amended`, `final`, `rebase`, `rebase-review` or `rebase-rereview`, for a fresh session `attempt`, for a step sent `step`, the runner's number for it, then `outcome=running`; where it ends `outcome`, `reason`, and `waited`, its seconds waiting out a quota limit), `commit` (`commit`, its id; then its subject), `review` (`round`, `verdict`, `dir`, `head`), `accepted` (`round`, `review`, `ruling`: what a review found, accepted by the owner), `fix` (`after`, the review it answers; `blocking`: `yes`, or `no` when nothing blocked: rule findings, and note findings from older versions), `slice_done`, `rebase_begin` (`before`, `onto`), `rebase_end` (`after`), `adopt` (`from`, the tip the ledger had; `changed` and `added`, the commits changed or added from outside), `final_gate` (`result`: `green`, `red`, or `repaired` once the repair of a red one is done; on the red one a repair answers, `log`), `await_approval` (`remote`, `onto`, `head`; plus `moved` or `realigned` when those apply), `landed` (`target`, its tip), `cleanup` (`kept`, what git would not remove), `park` (`reason`, `step`; then its detail), `ruling` (`file`, `scope`), `unpark` (`reason`, and `id`, the park it ends), `redo` (`from`, the branch's tip before; `kept`, the ref that keeps it; then the owner's words) |
| `gates.tsv` | one row per gate run, 12 TAB-separated fields: `t`, `gate` (`slice.<name>` or `final.<name>`), `rc`, `secs`, `base`, `head` (HEAD when it started), `head_after`, `clean_before`, `clean_after` (1 or 0), `checkout`, `log`, `cmd_fp` (the command's `git hash-object`) |
| `park` | kv: `reason`, `slice`, `step`, `t`, `id`, `notified`, `resolved`, `detail`; the screen beside it in `park.screen` |
| `rulings/<slice>.<n>.md` | a document named for the park's slice, `land` during the landing, and `topic` with the scope: header `park` (the id it answers; `approval.<t>` for a refused approval, `t` that of the request), `scope` (`slice` or `topic`; `topic` for `--topic` or a park whose slice is `-`), for `--accept` `accept: yes`, and for `--pilot` `by: pilot`; the body is the ruling |
| a session's `result.kv` | implementer: `status=done`, `blocked` or `plan_amend`. Reviewer: `status=done`, `verdict`, and `finding.<n>=<class>` per finding. Either counts only while its hash matches the completing `outcome.kv`'s `result_fp` |
| `workflow` | kv: `path`, `commit` (`in-place` for a workflow run where it is) |
| `supervisor` | kv: `pid`, `start`, `t`, `repeats`, `crashes`, `attempt`, and `stopped=crashes` once it gave up |

A row of a file appended to counts once it ends in a newline: the line a
writer is still writing is not read. Where a run stands is one reading of
the ledger, lib.sh's `fold_ledger`: a `redo` renews every row; an amendment
renews the reviews and the landing, while the slice under way keeps its
implementer; a `rebase_begin` or a red final gate renews the landing's steps,
whose rows count under the plan of the ledger's last row.
