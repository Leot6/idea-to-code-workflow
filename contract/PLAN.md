# PLAN.md — the plan contract

A **topic** is one complete goal, kept in one directory. Planning turns the
idea into a plan the owner signs; delivery turns that plan into reviewed
commits. The two stages share only the files this document defines: the plan
directory, `topic.kv`, and two handoff files. Either stage can be replaced by
anything that produces or accepts them.

## The topic directory

```
<topic>/
├── topic.kv          the project declaration; the owner decides every line of it
├── plan/             the plan: the one normative contract for implementation
│   ├── context.md
│   ├── invariants.md
│   ├── slices/<id>.md
│   ├── order
│   ├── pins
│   └── anchors
├── plan.converged    planning → delivery: the plan the owner signed
├── plan.amend        delivery → planning: the plan must change
├── planning/         the planning stage's own files
└── delivery/         the delivery stage's own files
```

The topic's name is the directory's name and matches `[A-Za-z0-9_-]+`.

The topic runs on its own checkout of the workflow, `<main checkout>-<topic>`
beside the workflow's main checkout: `workflow.sh <topic>` prints it, making
it the first time, and both stages run from it. It moves to another version
only when the topic adopts one, by `workflow.sh <topic> --adopt` run from a
checkout of that version. A topic adopts only a release, a commit tagged
`v<n>` (or `v<n>.<m>`, `v<n>.<m>.<p>`) whose tag message names the versions a
topic may adopt it from and on what terms; a commit between releases is never
adopted. It adopts between
steps, after every session of it is ended from its present checkout, whose
hooks those sessions run.

## Two file shapes

- **kv file** (`*.kv`): one `key=value` per line. The value runs to the end
  of the line: no quoting, no trailing comment. Lines starting with `#` and
  blank lines are ignored. A key appears once.
- **document**: header lines `key: value`, ended by the first blank line;
  then a body. Programs read the header and nothing else; the body is for
  agents and people.

## The plan

The plan is written at the level of commits grouped into slices. It names
what changes by symbol and never carries line numbers, commands to type or
code: those go stale as the code moves, and the implementer reads the code
anyway. Any statement that something is absent or no longer holds states the
range that was searched. Focus lasting detail on what a cold future reader
with no chat history cannot deduce — domain semantics, owner trade-offs and
rejected options, empirical quirks, invariants and independent behavior-level
checks — and reuse the repository, standard libraries or already-adopted
mature tools for generic jobs when they keep domain semantics (without adding
unnecessary dependencies).

Every part of the plan is needed: a slice, a guarantee or a commit's
change when, without it, the code and the other parts would break a
requirement (what `context.md`, the project's rules or its gates require,
or what the code does today on the project's supported use that
`context.md` leaves as it is); a case when it alone is red on some
nearly-right implementation that breaks one; a commit when the change or a
case it carries is. What `context.md` requires of the code is needed too:
without it, someone using the code would get a wrong result or could not
do what they need, on an input the project's supported use is shown to
produce. Such a requirement asks only for that outcome: against something
else that gives it, a where or how its line sets stands only when the line
names that thing and says the owner kept it knowing that. One with no such
outcome stands only when its line says he kept it knowing so. Assume a
cooperating operator on their own machine unless `context.md` declares an
adversary or untrusted boundary; explicit security, permission, isolation,
data-integrity and recovery requirements bind within that boundary, and rare
inputs supported use genuinely produces stay in scope. Constructing a failing
input does not by itself expand scope: a new defense needs a supported-use or
declared-boundary basis, a real consequence, and ownership grounded in the
plan, project rules or interface contract rather than assigned to a caller or
external check.

### `context.md`

The plan's shared statement of need and constraints. A session receives it
when its prompt names the plan or this file. It has these sections:

- `## Core need` — three to five sentences the owner confirmed: what this
  change must achieve, as outcomes someone can observe, and what matters
  most. Every later trade-off is judged against them.
- `## Scope` — what is in and what is out, each line with where it comes
  from: a passage of the owner's words ("…"), or "author's inference". A
  line that is in also says what someone using the code would see without
  it, and on which input. State any trust or untrusted-input boundary and
  what gates and slice self-checks prove versus callers or `## Before landing`.
- `## Coverage` — a table mapping each in-scope line to the slices that
  realize it, or to the line under `## Before landing` that leaves its
  proof to the owner.
- `## Compatibility and rollback` — only when the change touches an external
  contract, a persisted format, or something hard to undo.
- `## Before landing` — only when the need is proved by what no commit and
  no gate can give: a run on another system, a measurement that takes
  hours. Each line says what the owner runs on the topic branch and the
  result he accepts. It is his to do when the topic is ready to land; no
  slice carries it.

### `invariants.md`

What holds across slices: structure, the guarantees table, naming,
configuration, commit conventions. A guarantee is stated here and nowhere
else; slices cite it. It is stated as the outcome someone using the code can
observe, not as the steps that produce it: steps get rearranged for reasons
of their own, and a broken outcome shows.

### `slices/<id>.md`

A **slice** is the unit of execution: a small group of commits one session
implements and one review covers. Its id matches `[A-Za-z0-9_-]+` and names
its file, `slices/<id>.md`, a document. An id is a label no commit message
would use as a word (`s3`, not `parser`): what is built never names a slice.

Everything a slice asks for ends in its commits. A tool the plan needs is
code in the product repository, built and reviewed as any other. Work on a
file kept outside the repository, or a run on another system, is no slice's:
no pin fixes it, no gate runs it and no review reads it. What the need still
asks of such work goes under `## Before landing`.

Header:

| key | times | value |
|---|---|---|
| `after` | at most once | the ids of the slices this one depends on, space-separated |
| `risk` | at most once | `high`; absent otherwise |
| `commit` | once per planned commit, in order | `<lines> <summary>`: a conservative estimate of the commit's diff lines, then one sentence saying what it does |

Body: three required sections, each a heading at the start of a line
followed by at least one non-blank line.

- `## What` — what changes, by symbol. A text in the repository that
  states as current a rule, a value or a name the slice replaces or removes
  (a comment, a document, a test's name or message, a value a fixture
  derives from it) is part of its change: named here where it is known,
  and its change all the same where it is not.
- `## Why` — why the change is needed: the requirement it serves, and what
  breaks it without the change: an input, with what shows that the
  project's supported use produces it, or, for a rule or a gate on the code
  itself, the place that would fail it.
- `## Self-check` — the check that locks it: the case's name, what it
  asserts, and why it is red while the change is missing or nearly right:
  the rule left out, applied in the other order, at the wrong edge, or in
  the wrong case. Each case must fail on the specific fault it claims to
  lock (missing an unrelated fault does not invalidate it); sufficiency
  belongs to the slice's and existing related tests together, so a new case
  is needed only when the combined suite still passes a nearly-right
  implementation that breaks a requirement. Place each case where right and
  nearly-right part: at an edge of the input (empty, the last one, a value
  that looks like another), where two rules both apply or two events can
  come in either order, or where work is cut off and taken up again. A slice
  that changes no
  behaviour, because it only moves code or changes only tests, the data they
  run on, comments or documents, says so here. It has no case that is red
  without it: it names the cases that already hold that behaviour, green
  before it and after, and for a case it adds or changes, the nearly-right
  implementation that case is red on. What it changes is read in its diff;
  no case asserts it. For a part that builds a check or validator, bound its
  acceptance with the finite list of mistakes it must catch and state what it
  leaves out (such as bypasses or unlisted patterns); missing an unlisted
  mistake is not a breach of its contract, though crashing, refusing sound
  supported-use inputs, or corrupting state still is.

Optional sections: `## Reference commits`, `## Invariants` (the ones this
slice touches), `## Pitfalls` (slice-local rejected options and empirical
quirks delivery must not re-open; cross-cutting ones belong in `context.md`
or `invariants.md`), and `## Known open`: what the plan leaves open
on purpose, each entry a question and the default the implementer follows.
When the case arises and its default does not fit, the implementer asks the
owner.

All behavioural requirements, invariants and acceptance rules belong in
`context.md`, `invariants.md` and `slices/<id>.md`, never in parallel
specifications. Additional files under `plan/` (outside `slices/`, `order`,
`pins` and `anchors`) are only for frozen verbatim deliverables or raw data
fixtures not yet in the product repository, cited by path where needed; the
plan hash covers them, and a slice's session reads only the ones `context.md`,
`invariants.md` or that slice cite. A name a slice uses is defined in those
files or in the product repository: an implementer receives them and not the
other slices.

### `order`

At least one slice is listed. The slice ids, one per line, nothing else. It
is the only execution order. Every slice file is listed exactly once, and
every id in a slice's `after` stands on an earlier line.

### `pins`

The file is required and names at least one pin. A **pin** is a commit the
plan rests on: a fixed review checkout of one repository at a recorded
commit. One line per pin, three TAB-separated fields: the pin's name
(`[A-Za-z0-9_-]+`), the checkout's path, the full commit id.

A pin holds while its checkout's HEAD is that commit and no tracked file is
modified. Untracked files left by running evidence do not count. A review
checkout is its topic's own, a worktree detached at the pin: delivery
removes it when the topic lands, unless it no longer stands so.

The pin named `tip` is the topic branch's, and no other pin may take the
name. A plan handed back after delivery made commits gets it, at
`plan.amend`'s `tip`: what is not yet built starts from the code as it
stands, and is planned on it. Every other pin is on the target's side.
An anchor on `tip` holds only lines the topic branch wrote, every line of
its region. Lines the branch left as they were go on a pin on the target's
side, where a change the target makes to them is still seen; a region the
branch changed in part takes both.

### `anchors`

An **anchor** is a region of code at a pin that the plan depends on. One line
per anchor, six TAB-separated fields:

| field | value |
|---|---|
| id | unique in the file, `[A-Za-z0-9_-]+` |
| pin | a pin's name; the pin's checkout must be a worktree of the product repository (`repo` in `topic.kv`) |
| path | the file, relative to the repository root |
| start, end | the region's first and last line at the pin |
| name | a word that occurs in the region, for the reader |

The pin fixes the region's content; line numbers only locate it. An anchor is
checked against another commit of the product repository by looking in the
same file for the region's lines as one identical consecutive run. A line is
compared without its terminator, so a file's last line reads the same with
or without a final newline.

| result | condition |
|---|---|
| `same` | found at the same position |
| `moved` | found at another position |
| `changed` | the file exists and the run is not in it |
| `missing` | the file does not exist |

`same` and `moved` pass. When the run occurs more than once, the occurrence
nearest the old position counts. Only registered regions are checked: a
commit that touches nothing registered changes no result.

Which commit an anchor is checked against follows its pin. On the target's
side it is where the topic branch starts: the target branch, until there is
a topic branch. For the pin `tip` it is the topic branch's tip, and never
the target: the target cannot change what only the topic branch has, so a
check that asks what the target changed leaves those anchors out. They
follow the branch alone, also once the target has come to hold the same
lines: a change the target then makes to them is not seen through them.

## The tools

All take the topic directory and need bash 4.4 or later and git; `anchor.sh`
needs perl too. `plan_check.sh` and `anchor.sh` exit 0 when what they checked
holds; 1 when it does not, printing one line per problem; 2 when they refuse
a request, on a usage error, or on something unreadable. `workflow.sh` exits
0, or 2 when it refuses or is used wrongly.

| command | what it does |
|---|---|
| `plan_check.sh check <topic>` | the plan's structure: `order` and the slice files match one to one; every `after` stands earlier; every slice lists a commit and fills its three sections; every pin's checkout stands on its commit with no tracked file modified; every anchor's region exists at its pin |
| `plan_check.sh hash <topic>` | prints the plan hash |
| `plan_check.sh converged <topic>` | whether the plan hash equals `plan.converged`'s |
| `plan_check.sh topic <topic> planning\|delivery` | whether `topic.kv` is valid for that stage |
| `anchor.sh pin <topic> <name> <checkout>` | records a review checkout, at the commit it stands on, as a pin; the name `tip` only while `plan.amend` is there |
| `anchor.sh add <topic> <pin> <path> <start> <end> <name>` | registers an anchor after checking that the pin is a worktree of the product repository, that the region exists there, that the name occurs in it and, on the pin `tip`, that the topic branch wrote every line of it since `plan.amend`'s `base`; prints the new id with the region's first and last line, to be confirmed by eye |
| `anchor.sh rm <topic> <id>` | removes an anchor |
| `anchor.sh check <topic> <commit> [<tip>]` | every anchor against that commit, one line each beginning `anchor: <id> <result>`; a `changed` anchor comes with the file's diff. With `<tip>`, the anchors of the pin `tip` are checked against `<tip>` instead, or left out when `<tip>` is `-` |
| `anchor.sh repin <topic> <pin> <commit>` | moves the pin and its checkout to that commit and rewrites its anchors' line numbers; refused while one of them is `changed` or `missing` |
| `workflow.sh <topic> [--adopt] [--check]` | prints the topic's own checkout of the workflow, making it the first time; `--adopt` moves it to the annotated `v<n>[.<m>[.<p>]]` release tag of the checkout the command runs from and prints the tag message on stderr; `--check` refuses what the same request would refuse, and changes nothing |

`plan_check.sh check` judges structure only. No tool parses a
programming language or judges whether a change matters.

## The plan hash

The hash names one exact state of `plan/`. For every regular file under
`plan/`, in bytewise order of its path relative to `plan/`, write the line
`<oid> <path>` where `<oid>` is `git hash-object --no-filters <file>`; the
hash is `git hash-object --stdin` of those lines. `plan_check.sh hash` prints
it.

## `topic.kv`

Both stages read it and neither writes it. A key not listed here is an
error.

| key | required | meaning |
|---|---|---|
| `repo` | yes | absolute path of the product repository |
| `target` | yes | the branch the topic lands on |
| `branch` | delivery | the topic branch; not the target |
| `checkout` | no | path of the topic checkout; by default `<repo>-<topic>`, beside the repository |
| `prepare` | no | the command that makes a fresh checkout ready to run gates |
| `rules` | no | the project's rules file: an absolute path, or a path relative to the repository root that exists on the target branch |
| `gate.slice.<name>` | no | a slice gate: a command that verifies one commit |
| `gate.final.<name>` | no | a final gate: a command that verifies the topic's last commit |
| `cap.commit_lines` | no | the project's own limit on one commit's diff lines |
| `cap.file_lines` | no | the project's own limit on one file's lines: a number, then, where one number does not say it, the project's words for the rest (`600, test files 900`) |
| `commit.subject_regex` | no | an extended regular expression every commit subject matches |
| `commit.trailers` | no | trailers every commit carries, comma-separated |
| `commit.forbid_trailers` | no | trailers no commit carries, comma-separated, matched without regard to case |
| `slice.max_commits` | no | commits per slice; 8 when absent |
| `slice.max_diff_lines` | no | diff lines per slice; 2500 when absent |
| `slice.max_files` | no | files per slice; 30 when absent |
| `<role>.backend` `<role>.model` `<role>.effort` | per role used | which CLI, model and reasoning effort a role's sessions run on |
| `slice.<id>.<role>.<key>` | no | the same three keys for one slice, for `implementer` and `reviewer`, the roles that work slice by slice; wins over `<role>.<key>` |
| `notify.cmd` | no | this topic's notification command, in place of the machine's |

Roles: `verifier`, `meta`, `red`, `arch`, `execution`, `implementer`,
`reviewer`; the session the owner talks to he starts himself. Planning needs
`repo`, `target` and the roles it dispatches; delivery needs every required
key, `implementer` and `reviewer`.

Gates run in the order their lines appear, from the root of the checkout
under test, with the range under test in the environment: `GATE_BASE` and
`GATE_HEAD`, the range being `$GATE_BASE..$GATE_HEAD`. A slice gate is handed
one commit; a final gate is handed every commit of the topic. The exit code
is the verdict. A project script that can check only one commit loops over
the range itself. A gate or the `prepare` command run by the workflow is
given only `HOME` and `PATH` of its environment: a command that needs
anything else, a toolchain's home or a virtual environment, sets it itself.

The workflow sets no per-commit or per-file limit of its own: the two
`cap.*` keys repeat limits the project already enforces, and with no key
there is none. A slice marked `risk: high` takes half of each `slice.max_*`
value.

## `plan.converged`

Written by planning when its convergence gate passes and the owner has
signed; read by delivery, which runs only while the plan hash equals `hash`.
A document with no body.

| key | value |
|---|---|
| `hash` | the plan hash that was signed |
| `time` | when, in seconds since the epoch |
| `signed` | where the owner's signature is recorded |

## `plan.amend`

Written by delivery when the plan must change; read by planning, which
amends the plan, converges it again, writes a new `plan.converged` and
removes this file. A document.

| key | value |
|---|---|
| `cause` | `implementer`, `reviewer`, `anchor`, `final_gate` or `owner` |
| `base` | the commit the topic branch now starts from |
| `tip` | the commit the topic branch now stands at: `base` when delivery has made no commit |
| `done` | the completed slices, in order; they may not change |
| `open` | the slice under way, whose commits are on the branch; empty when none. It stays next after the completed slices, or is dropped |

The body carries the reason, the relevant slice or anchor ids, and an
`Evidence: <path>` line for the run's ledger.
