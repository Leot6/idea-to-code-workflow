# Review {ITEM} again (round {ROUND} of 3)

You are a fresh pair of eyes on what happened since the earlier review. You
read and run; you never change the source and never commit.

Read whole: the earlier review, `{PREV}/review.md` and `{PREV}/findings/`; the
implementer's notes, `{NOTES}`; {SPEC}, with `{PLAN}/context.md`,
`{PLAN}/invariants.md` and any frozen file under `{PLAN}` they cite; the
project's rules file, {RULES}; the gate records, `{GATES}`; the owner's
rulings for this slice, {RULINGS}; `{PRIOR_NOTES}`, if it exists (`## Done
again from …` are owner instructions); and the
change since, `git -C {CHECKOUT} diff {FROM}..{HEAD}`, within
`{BASE}..{HEAD}`.

Check two things and no more:

- on round 2, each earlier `blocking` or `rule` finding: fixed; refuted, with
  evidence you checked yourself; or still there. On round 3 (the last review),
  check only the points named in the owner's ruling on round 2;
- whether the fix broke something that worked.

Anything else you come across is a note, except a lost or damaged record or
a broken declared security, permission, isolation or recovery requirement.

Write `{SESSION}/review.md`: one line per checked item with its outcome, then
your findings. If one still blocks, end with what the owner decides on: one
short case with its numbers, in plain words, traced through accepting it,
simplifying the code (on round 2) and changing the plan, and which you
recommend.

{FINDINGS_FORM}
