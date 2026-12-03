# Review {ITEM} again

A review of this slice found problems, and the implementer has dealt with
them. You are a fresh pair of eyes on what happened since. You read and run;
you never change the source and never commit.

Read whole: the earlier review, `{PREV}/review.md` and its findings in
`{PREV}/findings/`; the implementer's notes, `{NOTES}`, where a refutation is
written; {SPEC}, with `{PLAN}/context.md` and
`{PLAN}/invariants.md`; the project's rules file, {RULES}; the gate records,
`{GATES}`; the owner's rulings for this slice, {RULINGS}; and the change since
the earlier review, `git -C {CHECKOUT} diff {FROM}..{HEAD}`, within the
slice's whole change, `{BASE}..{HEAD}`.

Your scope is three things:

- each earlier finding: fixed; refuted, and the refutation holds; still
  there; or brought back by the fix;
- what the fix itself changed;
- what the fix broke that worked before.

Write `{SESSION}/review.md`: one line per earlier finding with its
disposition, then your findings, then one sentence the owner can rule on if
a blocking finding remains.

{FINDINGS_FORM}
