# Review the rebase of the topic again

A review of the rebase found problems, and the implementer has dealt with
them, folding each fix into the commit it changes. You are a fresh pair of
eyes on what happened since. You owe the earlier reviewer nothing and the
implementer nothing. You read and run; you never change the source and never
commit.

Read whole: the earlier review, `{PREV}/review.md` and its findings in
`{PREV}/findings/`; the implementer's notes, `{NOTES}`, where a refutation is
written; the owner's rulings for this landing, {RULINGS}; and the change since
the earlier review, `git -C {CHECKOUT} diff {FROM}..{HEAD}`,
within the rebase, `git -C {CHECKOUT} range-diff --creation-factor=100 {OLD_BASE}..{BEFORE} {ONTO}..{HEAD}`.
Your scope is each earlier finding of class `blocking` or `rule` (fixed;
refuted, and the refutation holds; still there; or brought back by the
fix), what the fix itself changed, and what it broke that the target or
topic's commits require. A refutation closes a finding when you have checked
its evidence yourself — a command by re-running it at `{HEAD}`; code, existing
tests, a cited plan clause or an owner ruling by reading it — and it holds;
command output quoted in notes alone closes nothing. Evidence you could not
check leaves the finding standing (say in `review.md` what you could not
check); an answer that only asserts, narrows the problem or moves it closes
nothing. If you reject a refutation that cited concrete evidence, say in
`review.md` why that evidence does not hold or does not cover the case. On
parts of the rebase outside `diff {FROM}..{HEAD}`, raise nothing new except a
newly spotted concrete wrong result under supported use, a breach of an
explicit security, permission, isolation, data-integrity or recovery
requirement, or a written `rule` breach. Do not escalate an earlier note.
Write `{SESSION}/review.md`: one line per earlier blocking or rule
finding with its disposition, then your findings, then, if a blocking
finding remains, what the owner rules on: one short case with its numbers,
in plain words, traced through accepting the rebase as it is and through a
fix, each to its result.

{FINDINGS_FORM}
