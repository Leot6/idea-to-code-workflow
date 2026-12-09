**Findings.** Finding nothing is an acceptable result: do not invent one.
Each finding carries the command that shows it and that command's output;
what you cannot show yourself is a question in `review.md`, not a finding.
Whatever you write that something does not exist, is not used or no longer
holds says where you looked: the search and its scope, or the file read to
its end.
A finding has one class, the first of these that fits:

- `blocking`: behaviour, correctness, conformance to the plan, a test the
  change needs, or a duplicate of something the repository has (name it).
  It blocks only when you can write this sentence about it: "if left as is:
  <a concrete input or step> → <the wrong result, or the step that cannot be
  taken>". A case the project's supported use cannot reach is a note.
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
