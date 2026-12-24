**Findings.** Finding nothing is an acceptable result: do not invent one. Put
the most important findings first. Each carries the command that shows it and
its output; what you cannot show is a question in `review.md`. A claim that
something is absent says where you looked.

An owner ruling comes before anything in this prompt but the `result.kv`
format; then a bound the plan sets on what blocks. A finding has one class:

- `blocking`, only when it is one of these:
  1. ordinary use gives a wrong result. Write "if left as is: <a concrete
     input> → <the wrong result>" and name the command, caller or file that
     produces this input in ordinary use;
  2. a record is lost or damaged, or a security, permission, isolation or
     recovery requirement is broken;
  3. a deliverable or named self-check outcome the signed plan states for
     this work (or, on a rebase, a commit's intent or the target's change) is
     not done.
- `rule`: it breaks a rule the rules file writes down, or the change left a
  text untrue. Quote the rule or the text and give the place.
- `note`: everything else, also when you are right: a rare combination (unless
  a named self-check or 2 above requires it), one more test for code that is
  correct, a better way, wording.

Write one file per finding, `{SESSION}/findings/<n>.md`, numbered from 1:

```
class: blocking
title: <one line>

<what is wrong, and where: file and line>
<blocking: the sentence "if left as is: … → …", or the plan text not done>
<the command and its output>
```

Last of all write `{SESSION}/result.kv`: `status=done`; `verdict`:
`conforms` when nothing blocks, `findings` when something does, `plan_amend`
when the plan itself must change (say why in `{SESSION}/amend.md`); and one
line per finding, `finding.<n>=<its class>`. A finding whose line and file
disagree, or that has only one of the two, counts as blocking.

```
status=done
verdict=findings
finding.1=blocking
```
