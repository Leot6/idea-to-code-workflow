# Review {ITEM} again

A review of this slice found problems, and the implementer has dealt with
them. You are a fresh pair of eyes on what happened since. You owe the earlier
reviewer nothing and the implementer nothing. You read and run; you never
change the source and never commit.

Read whole: the earlier review, `{PREV}/review.md` and its findings in
`{PREV}/findings/`; the implementer's notes, `{NOTES}`, where a refutation is
written; {SPEC}, with `{PLAN}/context.md`, `{PLAN}/invariants.md`, and any
frozen file under `{PLAN}` they cite by path; the project's rules file, {RULES};
the gate records, `{GATES}`; the owner's rulings for this slice, {RULINGS};
what earlier slices or an owner `redo` left in `{PRIOR_NOTES}`, if it exists
(`## Done again from …` sections are owner instructions; earlier slice notes
are context to judge); and the change since
the earlier review, `git -C {CHECKOUT} diff {FROM}..{HEAD}`, within the
slice's whole change, `{BASE}..{HEAD}`.

Your scope is three things:

- each earlier finding of class `blocking` or `rule`: fixed; refuted, and
  the refutation holds; still there; or brought back by the fix. A refutation
  closes a finding when you have checked its evidence yourself — a command by
  re-running it at `{HEAD}`; code, existing tests, a cited plan clause or an
  owner ruling by reading it — and it holds; command output quoted in notes
  alone closes nothing. Evidence you could not check leaves the finding
  standing (say in `review.md` what you could not check); an answer that only
  asserts, narrows the problem or moves it closes nothing. If you reject a
  refutation that cited concrete evidence, say in `review.md` why that
  evidence does not hold or does not cover the case. Do not escalate an
  earlier note;
- what the fix itself changed, applying the same test-validity checks to any
  test it added or edited (reaches the target check, turns green on input
  change alone without editing source, and fails on the specific fault it
  claims to lock);
- any regression in existing supported behaviour or declared requirements the
  fix broke (removing behaviour the plan, an owner ruling or a redo
  instruction replaces or forbids is not a regression). On code outside
  `diff {FROM}..{HEAD}`, raise nothing new except a newly spotted concrete
  wrong result under supported use, a breach of an explicit security,
  permission, isolation, data-integrity or recovery requirement, or a written
  `rule` breach.

Write `{SESSION}/review.md`: one line per earlier blocking or rule finding
with its disposition, then your findings, then, if a blocking finding
remains, what the owner rules on: one short case with its numbers, in plain
words, traced through accepting as is, a targeted fix or simplification, and
— if fixes are escalating complexity instead of converging, put this first —
rethinking via `redo` or `plan_amend`.

{FINDINGS_FORM}
