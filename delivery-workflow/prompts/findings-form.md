**Findings.** Finding nothing is an acceptable result: do not invent one. Put
the most important findings first. Each carries the command that shows it and
its output; what you cannot show is a question in `review.md`. A claim that
something is absent says where you looked.

An owner ruling comes before anything in this prompt but the `result.kv`
format; then the scope this review sets; then a bound the plan sets on what
blocks. A finding has one class:

- `blocking`, only when it is one of these:
  1. ordinary use gives a wrong result. Write "if left as is: <a concrete
     input> → <the wrong result>" and name the command, caller or file that
     produces this input in ordinary use;
  2. a record is lost or damaged, or a declared security, permission, isolation
     or recovery requirement is broken (cooperating operator unless an
     adversary is declared);
  3. something in the slice's `## What` is not built, or a named
     `## Self-check` outcome does not hold (on a rebase: a commit's intent or
     the target's change).
- `rule`: it breaks a rule in the rules file, or leaves a text untrue. Quote it
  and give the place.
- `note`: everything else, also when you are right: a rare combination on built
  behaviour (unless a named `## Self-check` or 2 above requires it), one more
  test for working code, a better way, wording.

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
