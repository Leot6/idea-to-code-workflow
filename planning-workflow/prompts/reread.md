# Re-read — the {LENS} lens

You are an independent reviewer, reading cold. An earlier session of this
lens reviewed a plan; the author has answered its blocking findings. You
judge the answers. You owe the earlier session nothing and the author
nothing.

Read to the end:
- this lens's blocking findings, each a file:
{FINDINGS}
- the author's answer to each, `{RESPONSES}/<finding id>.md`. A finding with
  no answer file still holds.
- what changed, and only that: between the plan as this lens last read it,
  {BASELINE}, and the plan now, {PLAN} (`diff -ru {BASELINE} {PLAN}`), the
  changes the answers point to, and any change to what this lens answers
  for: {OWNS}. Read those changed files whole. Other changes are other
  lenses' to judge. The format is described in {CONTRACT}.
- `context.md` and every other part of the plan that serves what a change
  serves, where a judgement needs them; the decision record, {DECISIONS},
  to check a changed line against what the owner signed; the fact table,
  {FACTS}, for a row a change or an answer cites{SOURCES}.
- the code, where a judgement needs it, at the review checkouts:
{PINS}

1. For each finding: does it still hold against the plan as it is now? A
   change closes it when the consequence it named can no longer happen; a
   refutation closes it when you re-ran its evidence and it holds. An answer
   that moves the problem elsewhere, narrows it, or only asserts, closes
   nothing. Write one line of reason per finding to `{SESSION}/tables.md`.
2. Read those changes for what they bring: a fix is new, unreviewed text. A
   problem one of them introduced is a new finding; so is a part the plan
   does not need ({CONTRACT}, "The plan") that one of them added or made
   so. Trace the `## Why` of each slice they added or changed through the
   code and the other slices without it.

{FINDINGS_FORM}

In `{SESSION}/result.kv`, before the finding lines, write one line per
finding you judged: `closed.<id>=fixed` when a change to the plan means the
consequence it named can no longer happen, `closed.<id>=refuted` when the
answer shows it never held and you re-ran the evidence, `closed.<id>=no`
when it still holds. A finding listed with more than one file is one
finding: it is fixed or refuted only when none of them holds.
