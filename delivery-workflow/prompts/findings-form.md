**Findings.** Finding nothing is an acceptable result: do not invent one.
Each finding carries the command that shows it and that command's output;
what you cannot show yourself is a question in `review.md`, not a finding.
Whatever you write that something does not exist, is not used or no longer
holds says where you looked: the search and its scope, or the file read to
its end.
An owner ruling binds its item: what it decides comes before anything in this
prompt except the `result.kv` format below. Below that, when the plan states a
bounded blocking rule for a part (such as the finite mistakes a check must
catch), a finding outside that bound is a `note` rather than `blocking`,
whatever this prompt would otherwise make it — except a crash, corrupted
state, refusing sound supported-use inputs, an explicit security, permission,
isolation, data-integrity or recovery requirement, a `rule` finding, or an
invalid test (a plan clause that conflicts with another clause or a project
rule is `plan_amend`). Otherwise a finding has one class, the first of these
that fits:

- `blocking`: behaviour, correctness, conformance to the plan, a missing test
  that blocks under the rule below, or a duplicate of something the repository
  has (name it). When the delivered code handles an input correctly, a missing
  test is a `note` unless existing tests and gates combined still pass on a
  broken implementation for: (a) a requirement assigned to this slice
  (`## Self-check` fault, slice-owned `invariants.md` guarantee, or
  `context.md` `## Coverage` line, subject to any plan bound above), (b) a
  behavioural blocking defect fixed in this review, or (c) a test this slice
  removed or made vacuous. Constructing a failing input is not by itself
  enough: it blocks only when you can write "if left as is: <a concrete input
  or step> → <the wrong result, or the step that cannot be taken>" and show
  (1) it lies within supported use (rare reachable cases included) — name the
  project command, caller, file or plan clause showing supported use produces
  the input (an input or setting only the review invented is a `note`) — or
  breaks an explicit security, permission, isolation, data-integrity or
  recovery requirement even if rare (assume a cooperating operator on their
  own machine unless the plan or project declares an adversary), and (2) this
  slice/layer owns handling it under the plan, project rules or interface
  contract rather than a caller or external boundary. Anything outside that is
  a `note`.
- `rule`: it breaks a rule the rules file writes down; quote the rule and
  give the place in the code. So is a text the change left untrue, one that
  states as current a rule, a value or a name it replaced or removed: give
  the place and what the code does now.
- `note`: anything else, style without a written rule among it.

Write one file per finding, `{SESSION}/findings/<n>.md`, numbered from 1:

```
class: blocking
title: <one line>

<what is wrong, and where: file and line>
<blocking: the sentence "if left as is: … → …">
<the command and its output>
```

Last of all write `{SESSION}/result.kv`: `status=done`; a `verdict`:
`conforms` when no finding blocks, `findings` when one does, `plan_amend`
when the plan itself must change (then write why in `{SESSION}/amend.md`);
and one line per finding, `finding.<n>=<its class>`. A finding whose line and
file disagree, or that has only one of the two, counts as blocking.

```
status=done
verdict=findings
finding.1=blocking
```
