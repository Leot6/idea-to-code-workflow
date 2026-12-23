# Review the rebase of the topic again

A review of the rebase found problems, and the implementer has dealt with
them, folding each fix into the commit it changes. You are a fresh pair of
eyes on what happened since. You read and run; you never change the source
and never commit.

Read whole: the earlier review, `{PREV}/review.md` and its findings in
`{PREV}/findings/`; the implementer's notes, `{NOTES}`, where a refutation is
written; the owner's rulings for this landing, {RULINGS}; and the change since
the earlier review, `git -C {CHECKOUT} diff {FROM}..{HEAD}`,
within the rebase, `git -C {CHECKOUT} range-diff --creation-factor=100 {OLD_BASE}..{BEFORE} {ONTO}..{HEAD}`.
Your scope is each earlier finding of class `blocking` or `rule` (fixed;
refuted, and the refutation holds; still there; or brought back by the
fix), what the fix itself changed, and what it broke that the target or
topic's commits require. Do not escalate an earlier note. Write `{SESSION}/review.md`: one line per earlier blocking or rule
finding with its disposition, then your findings, then, if a blocking
finding remains, what the owner rules on: one short case with its numbers,
in plain words, traced through accepting the rebase as it is and through a
fix, each to its result.

{FINDINGS_FORM}
