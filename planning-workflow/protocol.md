# planning — protocol

Planning turns a rough idea into a plan the owner signs. You, the **author**,
are the session the owner talks to. You write the plan; independent sessions
you dispatch check the facts it rests on and review it; a program counts what
is still open; the owner reads the plan and signs it. The plan's format is
`contract/PLAN.md`; this file says how to get there.

```
orient → facts → design → decide → draft → review → closing round → converge
```

Everything about a topic lives in its directory, outside this repository:

```
<topic>/
├── topic.kv            the owner's declaration (contract/PLAN.md)
├── plan/               the plan
└── planning/
    ├── facts.md        what the plan takes to be true of the code
    ├── design.md       the owner's words, shared understanding, the design and its forks
    ├── decisions.md    what the owner decided, in his words
    ├── briefs/         what was put to the owner, one file per sitting
    ├── responses/      your answer to each blocking finding, <finding id>.md
    ├── converged/      the plan as it last converged, kept by converge.sh (with converged.kv)
    ├── closeouts/      where each of your sessions stopped
    └── sessions/       one directory per dispatched session
```

Templates for the files you write are in `templates/`.

## Rules that hold throughout

- **"None" carries its range.** Whoever writes that something does not exist,
  is not used or no longer holds — you, a verifier, a reviewer — states what
  was searched: the grep and its scope, the file read to its end. A zero
  without a range is not a finding and not a fact.
- **Every trade-off is judged against the core need.** A fork's
  recommendation, a brief's Why, the benefit of an alternative a reviewer
  proposes: one that cannot say which sentence of the core need it serves,
  or which requirement it shows the plan does not need, is not discussed
  further.
- **Read whole, reason from the need.** Read a document, a function or a
  table to its end before relying on it. Reason from the core need and from
  the code as it is: the existing implementation is evidence, not a shape the
  design must keep.
- **Look outward and preserve what cannot be re-derived.** For a design part
  or a fork with no precedent in the repository, look for how others solved it
  (published designs, well-known projects) and say what you took from where.
  Compare what each reference guarantees, for which unit, and what it leaves
  out, not only its mechanism; verify against the code that the underlying
  tool or the plan's own change actually delivers the promised unit. A part
  that promises more than a reference gives names the supported-use failure
  that needs it. Prefer existing repository code, standard libraries or
  already-adopted mature tools over bespoke generic machinery, and put lasting
  detail in irreducible assets (`contract/PLAN.md`, "The plan").
- **Necessary and sufficient.** Propose what the core need requires within
  the project's supported use, declared trust boundary and ownership rules
  (`contract/PLAN.md`, "The plan"): no guard, flag, compatibility layer or
  check for a case nothing shows that use to reach; declared security,
  permission, isolation, data-integrity or recovery requirements stay in scope. Every requirement, the owner's own included,
  and every part of the plan answers one question: what goes wrong without it?
- **What blocks.** A review finding blocks only when it: (1) states "if left
  as is: <a concrete input or step> → <the wrong result, or the step that
  cannot be taken>" for a layer-owned failure (`contract/PLAN.md`) on an
  ordinary-use input (naming the command, caller or file), a lost or damaged
  record (also by an interrupted write or a restart), or a broken declared
  security, permission, isolation or recovery requirement; (2) quotes both
  sides with "if left as is: … → …" to show the plan cannot be built as
  written or contradicts itself, a signed decision, an authority or the
  project's rules; (3) shows a guarantee or `## What` behaviour has no
  self-check, or new behaviour has one passing without the slice's change; or
  (4) states "without it: …" for an unneeded part (`contract/PLAN.md`).
  Everything else — plan-format breaches (`contract/PLAN.md`) that leave each
  slice buildable and its result right, rare combinations or extreme inputs,
  another case, edge or tighter fixture on right, covered behaviour,
  alternatives, wording, style, comments — is a note: listed by title,
  starting no round. Finding nothing is an acceptable result.
- **Point at the source.** A file outside the plan that tells a later
  session what to do names the forks, the decisions, the fact rows and the
  rules it is to read then, with `decisions.md` read to its end: a later
  row may strike a default or overturn a decision. It does not restate what
  they say.
- **You do not judge your own work.** A fact is verified by a verifier; a
  blocking finding is closed by a re-read or by the owner. The programs count
  only what those sessions wrote.
- **The owner is asked only what only he can decide**, in a form he can
  decide from the page alone (`templates/brief.md`).

## 1. Orient

The owner has written `topic.kv`. Every command here runs from the topic's
own checkout of the workflow, which `contract/workflow.sh <topic>` prints,
making it the first time. Run `contract/plan_check.sh topic <topic> planning`
before anything else. Then give the owner the line that opens the topic's
panel, to run in a terminal of his own; it shows where the plan stands and
when it is his turn:
`bash <that checkout>/planning-workflow/monitor.sh <topic>`.

For each repository the topic touches, make a fixed **review checkout** and
record it as a pin: `git -C <repo> worktree add --detach <path> <target>`,
beside the repository so relative build paths resolve alike, then
`contract/anchor.sh pin <topic> <name> <path>`. Every session reads code
there and nowhere else; nothing else moves it. At each start of work confirm
every pin still holds (`contract/plan_check.sh check` says so).

## 2. Facts — `planning/facts.md`

Four parts.

1. **Authorities.** Every design document, earlier decision and opposing
   document that bears on the topic, each by a path that opens. A known
   opposing one is never left out. When there are none, say what was searched.
2. **The fact table.** One row per fact the plan will rest on: the claim, the
   evidence (a command and what it printed, or the range read), and last the
   anchors it depends on (`contract/anchor.sh add`), or `—`.
   An independent **verifier** re-runs the evidence and gives each row
   `verified` or `disputed` with its own evidence
   (`dispatch.sh <topic> verify <ids>`). Its record is kept as it wrote it.
   - A verdict holds for the row as written and for the content of its
     anchors. Restate a row and it is unverified again.
   - A disputed row: restate it and its evidence, and send it to one more,
     fresh verifier. If that one disputes it too, narrow the row to what the
     evidence shows, or withdraw it; a point the design cannot do without
     becomes a fork the owner decides (Decide, below).
3. **Not building twice.** When the design adds a function, a type or a
   module, a row says how the repository — and, for generic jobs, the
   language standard library or an already-adopted mature tool — does that
   job today: no equivalent (with the range searched), or one that falls
   short (where, and an input or domain quirk with the result it gives). It
   is verified like any other row.
4. **Where documents and code disagree.** The passage, what the code shows,
   and what you propose. One the plan would bear weight on goes to the owner
   as a brief item; the rest are recorded.

The verifier guards against a plan built on a wrong picture of the code.
Until a fact is verified, nothing that depends on it is put to the owner and
no drafting starts on it.

## 3. Design — `planning/design.md`

- **The owner's words**, verbatim; a document he gave as his idea is copied
  in whole.
- **The core need and the scope** go in `plan/context.md`, as
  `contract/PLAN.md` defines them, not here. The core need, distilled from his
  words, goes to the owner in the first brief (once signed, changing it
  overturns a signed decision); the scope goes to him to strike or keep.
- **Shared understanding**: your model of how things are and what is wanted,
  as claims with a worked example each, for the owner to strike line by line.
- **The design**, each part naming the fact rows it depends on and, where it
  replaces something, the traced path that shows why today's code falls short.
- **Forks.** Every place where the design could go one way or another and the
  commit table would differ is a fork: a row with the question, the options,
  your recommendation and one sentence of reason. When today's code may
  already give the result, relying on it, mended where it falls short, is
  one of the options. Each goes to one of three places, and its last cell
  records where it ended:
  - evidence can settle it (which is faster, which the code supports): write
    the comparison as a fact row, run both if need be, and let the verifier
    confirm the numbers. Try things in a throwaway checkout beside the review
    checkout and keep the change as a patch under `planning/`, so the
    verifier re-runs the same patch. Conclusion: the fact's id.
  - it is a one-way door (below): a brief item. Conclusion: the decision's id.
  - anything else: your recommendation stands and is listed in the brief's
    defaults digest for the owner to strike. Conclusion: `default`.

  Drafting starts when every fork has a conclusion. A rejected option and why
  stay in the fork row and the brief; carry slice-local ones (and empirical
  quirks) an implementer could re-try into that slice's `## Pitfalls`, and
  cross-cutting ones into `context.md` or `invariants.md`.

## 4. Decide — briefs and `planning/decisions.md`

A **brief** is one sitting's questions, at most 7, in the owner's language,
each item an example, a Why, a How and a What, as `templates/brief.md` lays
them out. Explain a term the first time it appears. Anything put to the owner
for a ruling takes this shape. Telling him a brief is ready, give him in the
conversation its defaults digest and each item's question and example as the
file has them, in order, and the file's path: he may rule from those alone.

**One-way doors**, the only things asked: it changes an external contract; it
reaches beyond the approved scope; it overturns a signed decision; it departs
from an authority; it puts on production behaviour a constraint or limit no
signed decision mentions. If the options all end in the same place, there is
nothing to ask, but for a requirement, a where or a how he set that the plan
does not need.

`decisions.md` is kept as `templates/decisions.md` says. A principle he
states is signed as a standing ruling of its own row, and later items of its
kind follow it, cited; it is never inferred from one particular ruling. A
ruling he gives unasked, in conversation, is recorded the same way.

When his answer asserts something about the code, verify it before it binds.
When a code fact contradicts a signed row, a brief item is mandatory, and its
only outcomes are overturn or reaffirm. So it is when evidence he did not
have shows that the plan does not need a requirement he set, or that
something else already gives what a where or how he set was for; a line he
keeps says what he kept it knowing. A decision of his that adds to or
changes what is required of the code is a line of `context.md` too,
quoting him.

Send a "person needed" notice when a brief is ready, when the plan can be
signed, and when something must be escalated: `runner/run.sh notify page
<event> "<message>"`, adding `--notify "<command>"` when `topic.kv` sets
`notify.cmd`. Then write a close-out and stop.

## 5. The commit table and its slices

Write the slice files in `plan/slices/` directly, including each `commit:` row;
do not copy that table into `design.md`. Check their order and interfaces
before drafting the rest: order; defined before used; interfaces across
commits; file sizes. When the project caps a commit's lines
(`cap.commit_lines`), learn how it counts and plan each commit at seven
tenths of the cap; one that is over on the estimate is split here. Before
you estimate a slice that replaces or removes a rule, a value or a name,
search the tracked tree for the texts that state the old one as current and
name them in its `## What` (`contract/PLAN.md`).

Group commits so a slice is one thing a reviewer can read in one pass, its text
and its diff together.

- It verifies alone: its self-check proves the slice, not a later one.
- It holds only what ends in its commits. A tool the plan needs is code in
  the repository, in a slice like any other. A run on another system, or a
  measurement that takes hours, is the owner's before landing: write it in
  `context.md`, as `contract/PLAN.md` says.
- Every boundary is green.
- Order by dependency and cut vertically: an interface before its users; one
  behaviour finished end to end rather than one layer laid across. A hard
  dependency goes into `after`.
- Semantic and mechanical changes do not share a slice, except a mechanical
  change of a dozen lines or so.
- Risky first, mechanical cleanup last.
- No tails: a slice leaves nothing inconsistent for a later one to tidy. Two
  neighbours that cannot avoid it are one slice.
- Merge when: one intent, overlapping places, a later commit needing an
  interface an earlier one adds. Split when: reviewable apart, disjoint
  places, over the size limit.

Limits, not targets: `slice.max_*` in `topic.kv` (`contract/PLAN.md`).
Mark a slice high when it carries a semantic decision across several parts, a
runtime change to the build, a wider external interface, or anything the
plan's "Compatibility and rollback" section lists.

## 6. Draft — `plan/`

Write the plan in the format of `contract/PLAN.md`, including what it asks
of a guarantee (the outcome, not the steps) and of a self-check (for new
behaviour, red without the slice's change; placed where right and
nearly-right part). For anything the
plan gives the product that runs for a long time or keeps state, say what
bounds it and what it does when killed at any moment and started again. A
pending decision that
does not change the commit table does not hold drafting up: write both
answers out and pre-land neither. One that would change the table is a fork
and is settled first. Several sessions may draft; they share `decisions.md`.

When a change touches an external contract, a persisted format or something
hard to undo, record a review checkout for each local consumer repository as
a pin (§1; anchors stay on the product repository) so every reviewer sees it
in `{PINS}`, record consumer behaviour facts in `facts.md`, and name the
consumers and migration path under "Compatibility and rollback" in
`context.md`.

## 7. Review

Four fresh sessions read the whole draft, once, in parallel: the three
lenses, `dispatch.sh <topic> review meta`, `… red`, `… arch`, and the
execution read, `dispatch.sh <topic> execution` (§8). They get fixed prompts
and none of your conclusions.

| lens | its question | it answers for |
|---|---|---|
| `meta` | does the plan meet the need? | `context.md` |
| `red` | how can this fail once shipped? | — |
| `arch` | is it put together soundly? | `invariants.md`, `order`, frozen files under `plan/`, each slice's header but its estimates, slices added or removed |

Each lens hands back its tables (they are for you and the owner) and one
file per finding, blocking or note. Answer every blocking finding in
`planning/responses/<finding id>.md`: change the plan, or give the evidence
that refutes it. An answer that changes the commit table is a fork (§3).
Answer findings that name the same parts together, so that one answer does
not remove what another relies on. You cannot close a finding yourself.

## 8. The closing round

The plan is not edited while a closing round runs.

1. **Re-read.** A lens comes back, as a fresh session, when it has a blocking
   finding to judge or you changed a part it answers for:
   `dispatch.sh <topic> reread <lens>`. It reads its findings still open,
   your responses, and what changed; it says of each finding whether it still
   holds, and names any new problem the changes brought.
2. **The execution read**: `dispatch.sh <topic> execution`. A fresh session
   walks, in order, the slices with no execution read of their present
   inputs (the dispatcher picks them), using the plan, project rules,
   declared gates and pinned review checkouts to expose missing decisions
   before later notes, rulings and branch states exist. It reports each thing
   it would have to decide that is not a local matter of how to write it.
   A slice walked before is given the copy of the plan its last sound walk
   read, or is walked whole when the project's rules or gates changed since,
   and the gaps that walk filed under it: the read judges those and what
   changed, and marks a problem it finds where nothing changed
   `pre-existing`, for you to record under the slice's `## Known open`. A
   gap is filed under the one slice whose implementer would stop; every read
   checks case names across all the slices, and a case two slices declare
   is a gap of the later one.
3. If a re-read or the execution read leaves something open, change the plan
   and run the closing round again. Two closing rounds at most (the gate
   counts them: each plan that re-reads and execution reads read, other than
   the one the reviews read); then it goes to the owner as a brief with three
   choices: accept the blocking findings still open (he signs a decision
   that names them under "accepts"), cut the scope that has them, or one
   more round. A gap blocks as a finding does ("What blocks"); one that does
   not is a note. Answer a blocking gap in the plan, or, when the answer does
   not change the commit table, with a default of yours: an entry under the
   slice's `## Known open` that names the gap's id (its session and number,
   `execution-7.2`), the question and the default. The owner reads every
   entry when he signs and strikes what he does not accept. A gap that would
   change the commit table is a fork (§3).

## 9. Converge

`converge_check.sh <topic>` prints what is open and five readings. It writes
nothing and can be run at any time. A plan signed and not handed back since
reads as it was signed.

| reading | what is counted |
|---|---|
| `facts` | fact rows not verified at their present text; anchors `changed` or `missing` against the target branch |
| `decisions` | decisions not signed; forks without a conclusion |
| `structure` | what `contract/plan_check.sh check` reports; planned commits over the project's cap; slices over the commit-count or estimated-diff-line limits. The architecture review owns the file-count limit |
| `review` | a lens with no result; blocking findings not closed; a part a lens answers for changed without its re-read |
| `executable` | for each slice: no execution read of its present inputs, or the blocking gaps the reads of them found that its `## Known open` does not answer |

Four things make the readings mean what they say:

- Every session that should have run has a result. One that never returned,
  kept failing or answered `status=blocked` is a broken instrument: the
  reading is not 0, and it is never recorded as skipped or as "no findings".
- A blocking finding is closed by a re-read that says so or by a signed
  decision that accepts it (its id in the decision's "accepts" cell). A
  finding that cannot be read as written counts as blocking.
- A verdict holds while what it read is as it is now. A re-read's: the plan
  files its finding names under `about:` (the whole plan when it names
  none), and the pins. An execution read's, for each slice it walked:
  every shared file under `plan/` (`context.md`, `invariants.md`, the pins,
  and any frozen files outside `order`, `anchors` and
  `slices/`), the project's rules (a rules file
  outside the repository by what it says) and gates, and each slice of the
  order up to and including it, but its `## Known open`; of such reads the
  latest holds, with the gaps it filed under the slice. A read that cannot
  be read as written (its `gaps=`, its gap files, a `slice:` that is not one
  slice it walked) counts for no slice. A gap is answered in its own slice:
  by a change there or in `context.md` or `invariants.md`, or under that
  slice's `## Known open`; its implementer reads nothing else.
- Only a result file that still has the fingerprint the runner recorded
  counts.

When every reading is 0, give the owner the plan and a report:
`converge_check.sh <topic> report` prints the plan hash and its pins, the
signed decisions, each lens and whether it read to the end, each slice's
execution read, every blocking finding with how it was closed, the files it
is about and the title each session that raised it gave it, the notes, and
every `## Known open` entry with its default; add the items you settled by
default, say which findings were answered by changing scope, a premise or
an authority, and list each in-scope line with what someone would see
without it, its slices and their estimated lines. Lead what you give him
with one line: what the plan changes in what the product does, slice by
slice, or that it changes nothing there, each slice saying so
(`contract/PLAN.md`). He reads and signs.
Record his words in a new row of
`decisions.md`, with the plan hash in the same row, then run
`converge.sh <topic> <decision id>`: it checks the gate once more and writes
`plan.converged`. Without his signature there is no `plan.converged`, and
delivery does not start.

If he objects instead, answer each objection without narrowing it, change the
plan, and run a closing round again. The next report follows its lead line
with his objections and what was changed for each; whether they are met is
his call when he signs.

## 10. Amendment

Delivery hands the plan back by writing `plan.amend` (`contract/PLAN.md`).

- Completed slices do not change and stay first in `order`. To change what
  they do, add a slice. The slice that was under way (`open`) has commits
  on the branch: it comes next, changed or not, or is dropped.
- What is not yet built starts from the topic branch as it stands, `tip` in
  `plan.amend`, and is planned on that code: every session of the amendment
  works in a review checkout there. While the branch has no commit of its
  own (`tip` is `base`), that is the pin on the target's side: move it there
  when it stands elsewhere (`contract/anchor.sh repin`). Once the branch has
  commits, make a review checkout at `tip` and record it as the pin `tip`
  (§1), or move that pin there when an earlier amendment recorded it. It
  takes only lines the branch wrote: `anchor.sh add` names any other line
  of a region and refuses it. Lines the branch left as they were are
  anchored on the pin on the target's side, moved to `base` first when
  they read otherwise there; a fact about a region the branch changed in
  part lists both anchors. The other pins stay,
  with their anchors and the verdicts read on them. `anchor.sh check <topic>
  <tip>` lists as `changed` their regions that read otherwise where the
  branch stands: a fact on one of them that an added or changed slice rests
  on is restated for the code at `tip`, anchored there and verified again.
- When anchors are `changed` or `missing` where their pin is checked
  (`base`; for the pin `tip`, `tip`), remove them (`anchor.sh rm`), move the
  pin there (`anchor.sh repin`) and register the regions anew (`anchor.sh
  add`); the facts on those anchors are unverified again and go to a fresh
  verifier.
- One fresh session reads the difference between the converged plan and the
  amended one: `dispatch.sh <topic> review diff`. It checks that the change
  resolves why `plan.amend` came back, touches nothing the owner decided,
  collides with no other slice, traces the `## Why` of each added or changed
  slice, and checks project rules, file limits, risk marks, and added or
  changed guarantees. Its blocking findings are closed like any lens's, by
  `… reread diff`.
- The execution read walks the slices not yet completed whose inputs
  changed, as in "Converge".
- The same gate applies, with three differences: the one lens is `diff`;
  anchors are checked against the commits `plan.amend` names, not the
  target branch; and a completed slice that changed or moved counts under
  `structure`.
- The owner reads the difference, led by the same line for what the
  amendment changes, and signs; `converge.sh` writes the new
  `plan.converged` and removes `plan.amend`. He starts delivery again.
- A converged plan changes in no other way: the gate counts a plan that
  differs from `plan.converged` while there is no `plan.amend`. When the
  owner wants it changed and delivery has started, delivery hands it back
  with cause `owner`. When delivery has not started, remove
  `plan.converged`: the plan is a draft again and converges the ordinary
  way.
- If the amendment drops a slice that was half built, what to do with its
  commits is the owner's decision when delivery next starts.

## Sessions

`dispatch.sh` starts each independent session through the runner, on the
backend `topic.kv` gives its role, waits for it, and prints how it ended. It
sends nothing while a pin's checkout is off its commit or has tracked files
changed, nor, in an amendment, until a pin stands where the topic branch
does: every session reads code there. A step that failed is run
again in a fresh session, three times at most; after the third, tell the
owner. When a session is handed back instead (an overloaded backend, a
person typing in it, a quota limit), tell the owner; `runner/run.sh wait
<session>` takes it up again. If the same step is handed back a second time
for the same cause (other than `operator`), end it with `runner/run.sh stop
<session>` and dispatch a fresh session. A session that answers `status=blocked` could
not do its work and wrote why: fix that and dispatch again. `runner/run.sh
status` shows every live session and how to look at one.

`dispatch.sh` waits for its session; it prints the session's directory when
it starts one. Run a round's sessions side by side, the execution read with
the rest, as background commands of your own CLI. If you must stop before they finish, they run on without you:
a later session takes each up with `runner/run.sh wait <session dir>` and
then ends it with `runner/run.sh stop <session dir>`. Name them in your
close-out.

Dispatching ends your forward work on what depends on the answer: do
independent work, or write a close-out and stop. Never read a verdict off a
session's screen, and never widen an assignment because it came back empty.

## Watching a topic

`monitor.sh <topic>` is the topic's panel, drawn by the runner's panel library
and read-only: it reads the topic's files and its sessions' records, runs
`converge_check.sh`, and asks git whether each review checkout still holds its
pin. From the top: the one state that wants a person's eyes, and when it is
the owner's turn, why (a brief to answer, a plan to sign, two closing rounds
that left it open, a session handed back, a kind of session that failed its
third attempt) and what to do; the repository and each pin; the stages (facts,
design, draft, review, closing, sign) with the gate's five readings and the
plan's size; the live sessions, each with a read-only attach command; their
clocks against the limits that end them, and the closing round; the last 8
sessions and how each went; where notices go.

`monitor.sh <topic> --once` prints one frame, whose first line is for a
program: `state=` one of `NOT_STARTED`, `RUNNING`, `NEEDS_OWNER` (with
`reason=` `brief`, `sign`, `closing`, `handed_back` or
`broken`), `AUTHORS_TURN`, `CONVERGED`, `AMENDMENT`.

## What a program reads

Only these; everything else in your files is for people and agents.

| where | what |
|---|---|
| `facts.md` | lines starting `\| F-<n> \|`: the id, and the anchors cell, the last (anchor ids, apart by spaces or commas, or `—`) |
| `design.md` | lines starting `\| K-<n> \|`: the last cell, a fork's conclusion (`F-<n>`, `D-<n>`, `default`; `—` while open) |
| `decisions.md` | lines starting `\| D-<n> \|`: the last cell, `proposed` or `signed`; the cell before it, the blocking findings the decision accepts, apart by spaces or commas (or `—`) |
| a slice's `## Known open`, in `plan/` | the gap ids its entries name (`execution-<n>.<m>`): those gaps are answered |
| a session's `result.kv` | `status=done`, or the session does not count · verifier: `F-<n>=verified` or `disputed` per assigned row · review: `finding.<id>=blocking` or `note` per finding · re-read: `closed.<id>=fixed`, `refuted` or `no` per finding judged, and its own new `finding.<id>` lines · execution read: `gaps=<n>`, the number of files it wrote under `gaps/`, each headed `slice:` with the one slice it is filed under and `blocking: yes` or `no` |
| a finding, `<session>/findings/<id>.md` | header `title`, and `about:` when it rests on some files of the plan only; its class is the result's line for it, and a line with no file, or a file with no line, counts as blocking |

A row is one line whose first cell is its id alone; a row whose first cell
starts with an id but holds more is counted as open. Cells are split on `|`,
so a `|` inside a cell is written `\|`. Ids are never reused:
a lens numbers its findings on from the number its prompt gives, and an id
two sessions raise is one finding that closes only when none of them holds.

## Close-outs

At every stopping point write `planning/closeouts/<n>.md` from
`templates/closeout.md`, `n` one more than the highest there by number,
never over an earlier one. The next session starts cold from it. Hand its
restart line to the owner as your last act, when you stop; once the plan has
converged there is none, for whatever takes the plan up has its own.
