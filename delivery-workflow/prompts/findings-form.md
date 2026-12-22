**Findings.** Finding nothing is an acceptable result: do not invent one.
Each finding carries the command that shows it and that command's output;
what you cannot show yourself is a question in `review.md`, not a finding.
Whatever you write that something does not exist, is not used or no longer
holds says where you looked: the search and its scope, or the file read to
its end.
A finding has one class, the first of these that fits:

- `blocking`: behaviour, correctness, conformance to the plan, an independent
  missing test (existing related tests combined still pass on a broken
  implementation), or a duplicate of something the repository has (name it).
  Constructing a failing input is not by itself enough: it blocks only when
  you can write "if left as is: <a concrete input or step> → <the wrong
  result, or the step that cannot be taken>" and show (1) it lies within
  supported use (including rare reachable cases) or an explicit security,
  permission, isolation, data-integrity or recovery requirement (assume a
  cooperating operator on their own machine unless the plan or project
  declares an adversary), and (2) this slice/layer owns handling it under the
  plan, project rules or interface contract rather than a caller or external
  boundary. Anything outside that is a note.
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
