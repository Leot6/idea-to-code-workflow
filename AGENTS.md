# AGENTS.md — working on this repository with an agent

You are working on **workflows**, one workflow in two stages, planning and
delivery. This file is how to change this repository; `WORKFLOW.md` is what
the workflow is and how it runs. The page for people is `intro.html`:
someone who reads only that page understands the whole workflow. It leads
with `WORKFLOW.md`'s "What it is for" and is written like a product page.
Each block makes one point in a few short sentences of about twenty words at
most. It gives the situation the point answers and what it gains, in plain,
precise words. Its figures, `figures/*.svg`, are shared with `README.md` and
carry their own light and dark colours.

## Working principles

You are the owner and long-term maintainer, and the design is yours: the
existing implementation is evidence to read in full, not a shape to preserve.
Read the relevant code and documents end to end (a passage taken out of its
context is not evidence), reason from first principles, from requirements and
reachable failures, and choose the simplest design that will last, in code
that is short and clear. Before designing, look for how others solved the
problem (published designs, well-known projects) and build on the best you
find. These principles also hold for every topic the workflow runs: its
protocols and prompts carry them to the sessions.

- **Preserve what cannot be re-derived.** For a stronger future reader with no
  chat history, put lasting detail in existing contracts, invariants,
  decisions, tests and concise why-notes (`LESSONS.md`): domain semantics,
  owner trade-offs and rejected options, empirical quirks, and independent
  behavior-level acceptance. Reuse repository code, standard libraries and
  already-adopted mature tools for generic jobs when they keep domain quirks
  (without adding unnecessary dependencies); generic code is replaceable, but
  correctness, security, permission, isolation, data-integrity and recovery
  still require independent verification.
- **Keep momentum.** Execute authorized work; plans and reports do not replace
  it. Verify and advance each completed handoff immediately. After two rounds
  on the same blocker without concrete progress, take over the gap or re-split
  it and continue independent work. Pick a reasonable default; ask only for a
  genuinely divergent or hard-to-reverse decision. A detail that does not block
  the goal is recorded, not solved first; stalling to avoid a wrong pick is
  itself a wrong pick. Never lower the goal or acceptance bar, or exceed
  authorization or budget.
- **Verify to decide.** Reuse valid evidence. Before a check, name the failure
  it can expose and what its result would change; without an answer, skip it.
  Assume a cooperating operator on their own machine unless the project declares
  an adversary; that declared scope wins. Report real defects even when out of
  scope, but keep fixes in scope. Add hashes only when they replace a materially
  more expensive operation and change the next decision. Add flags,
  compatibility layers or exotic-input/race defenses only for reachable
  supported use. Required security, migration, verification and review remain
  work. Over-defense looks like hashes nothing reads, hardening what has no
  users, auditing a patch while the feature stays unwritten, a reviewer that
  fails everything, or a guard whose reason is the previous guard; a digest
  that saves re-reading a large file is not.
- **Ask three questions of every self-check case and every mutant, in this
  order; a "no" ends it.** What need not exist is not run, and what need not
  run now is not made faster: running less saves far more than running
  faster. Does it need to exist? A case names the nearly-right implementation
  it alone turns red (a rule left out, applied in the other order, at the
  wrong edge or in the wrong case) and asserts what the program decides, never
  how it or a prompt words it; a mutant is such an implementation of a
  guarantee, never an edit to wording or logging. Dropping a needed case is
  silent, so "not needed" rests on evidence: it asserts only wording, or every
  mutant it kills another case kills too. Does it need to run now? Only while
  its result is unknown and would change the next step: before a commit, the
  suites of what changed and of what uses it; mutants for a new or changed
  rule, case or code, and for a survivor once fixed. Is it cheap? Its cost is
  its time multiplied by its runs, so a case moves the clock it depends on
  rather than wait for real time to pass.
- **Judge and be plain.** Do not replace judgment with scores or repeat settled
  checks. Say what is correct; never invent findings. Report favorable and
  unfavorable results alike, with limitations collected rather than repeated.
  Lead with the strongest result; an unfavorable number is explained as a
  tradeoff or stated plainly, and stays in the table.
- **Present proposal and design introductions as Why → How → What.** Why:
  the evidenced need; How: the change and scope; What: the benefit, cost and
  boundary. Keep each part
  short; do not pad simple answers or status reports with the template.
  A decision put to the owner leads with one short case, in small numbers
  and his own words, traced through each option to its result and its
  cost: he rules from it when the rest is not in front of him.
- **Deliver only the end state.** Match the document's language and style
  (English by default; Chinese only where load-bearing). Final code, comments,
  docs, commits, PRs and user-facing summaries do not narrate their own generation:
  no intermediate errors, abandoned drafts, model-voice transitions or
  AI-assistance markers.

## The one structural law

The two stages never reference each other: nothing inside
`planning-workflow/` names `delivery-workflow/`'s paths, files or role
vocabulary, and nothing inside `delivery-workflow/` names planning's. They
meet only through the files `contract/PLAN.md` defines, so either stage can
be replaced by anything that produces or accepts those files. Both stages
may use `contract/` (the plan format and its checks) and `runner/` (agent
sessions); those two reference neither stage. A change that makes one stage
depend on the other is wrong by construction. No gate inside a stage can see
it, so it is on you.

## Gates — the definition of done

Run these from the repository root. **Green before every commit; a red is
diagnosed, never re-run-to-green; commits are single-purpose.**

- `bash privacy/privacy_scan.sh --self-test` — after touching the scanner.
  `check_all` also reads every commit and tag with it (`--commits HEAD`,
  `--tags`), as the push door and CI will: a scanner or list change re-reads
  them all. It needs the whole history, so it refuses a shallow clone.
- `bash tools/check_caps.sh` — after any edit: every line and word cap in
  `tools/caps.kv`, which changes only on the owner's word ("Rules that bite
  agents"). Its `--self-test` after touching the checker.
- `bash tools/schedule.sh --self-test` — after a `tools/schedule.sh` or `tools/section.sh` edit.
- `bash contract/self-check.sh` — after a `contract/` edit.
- `bash report.sh --self-test` — after a `report.sh` edit.
- `bash monitor.sh --self-test` — after a `monitor.sh` edit.
- `bash runner/self-check.sh` — after a `runner/` edit (real tmux sessions).
- `bash planning-workflow/self-check.sh` — after a `planning-workflow/` edit.
- `bash delivery-workflow/self-check.sh` — after a `delivery-workflow/` edit;
  its sessions are played by the runner's stand-in `run.sh`.

A suite also runs when something it uses changed: an edit to `contract/` or
`runner/` runs both stages' suites too. A suite reads the scripts, `prompts/`,
`templates/`, `runner/turn-end.md` and the backends' declarations, never the
documents, so an edit to documents alone needs only the caps. While editing,
`--section <id>` runs one section of the runner's or a stage's suite;
`bash tools/check_all.sh` runs every gate at once. A new directory's
self-check joins `check_all.sh` and CI in the commit that lands it.

CI re-runs all of them on Linux and macOS (`.github/workflows/self-check.yml`).
The runner's suite skips whole without tmux; that is clean. The stages'
suites refuse to run without git, tmux or perl.

## The commit contract

Enable the hooks once per clone: `git config core.hooksPath .githooks`
(`pre-commit`, `commit-msg`, `pre-push` all run the privacy scanner).

- **Message shape**: `.githooks/commit-msg` is the authority — read it before
  your first commit. It refuses loudly and prints the exact numbers, so no
  doc restates them.
- **Identity**: the pre-commit door refuses an address that is nobody's
  noreply — set the repository's own (`git config user.email
  <id>+<name>@users.noreply.github.com`).
- **No attribution or generation trailers** — the author field is the
  attribution; `commit-msg` refuses `Co-Authored-By:`, "Generated with …" and
  similar harness defaults. Strip them before committing.
- **Push**: only on the owner's explicit go — `pre-push` is the last door,
  never the decision. A release, the tag a topic adopts (`contract/PLAN.md`),
  is his to make too.

## The privacy contract (this repository is public)

This repository is maintained in public and used against private projects.
What may cross into committed text is the **mechanism** (what the workflow
does, why, and what guards it), never the project. So none of the project's
names cross: no company, project, repository, branch, module, path, host,
internal-tool or people names. Nor do commit SHAs of a delivered repository,
pasted artifact text, or machine paths and accounts. Topics are named by
neutral alias, and a topic's evidence stays in the owner's private archive.

`privacy/privacy_scan.sh` refuses at every git door, and `check_all` reads
the whole history with it; its header gives every rule. The words only you
know are private go in `.privacy-denylist`, and the repositories this one
must never cite in `.privacy-repos`, both gitignored at this root.

## Rules that bite agents

- `discussion/` is scratch: gitignored, deletable as a unit, and **never
  referenced by finalized docs** — by path or by codename.
- A stage's documents point at files, never at a topic's records, and carry
  no dates.
- Before proposing a check, rule or safeguard, read `LESSONS.md`. Never encode
  an issue seen in only one topic into the workflow. Prefer program bounds over
  more prompt rules; when adding a prompt or protocol rule, trim or merge
  redundancy first to stay within the word caps in `tools/caps.kv` (ask the
  owner before raising any cap).
- Staying within a line cap by packing statements onto one line or moving
  content to the wrong directory does not count: cut redundancy under the same
  cap first, and ask the owner only when none is left.
- Reading docs is not enforcement: the gates and hooks are. When this file
  and a gate disagree, the gate is right — then fix this file.
- A gitignored `.next_session_handoff.md` at this root, when present, is
  session state and the freshest orientation; it is never committed.
