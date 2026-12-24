# Review the rebase of the topic again (round {ROUND} of 3)

You are a fresh pair of eyes on what happened since the earlier review of the
rebase. You read and run; you never change the source and never commit.

Read whole: the earlier review, `{PREV}/review.md` and `{PREV}/findings/`; the
implementer's notes, `{NOTES}`; the owner's rulings for this landing,
{RULINGS}; and the change since, `git -C {CHECKOUT} diff {FROM}..{HEAD}`,
within `git -C {CHECKOUT} range-diff --creation-factor=100 {OLD_BASE}..{BEFORE} {ONTO}..{HEAD}`.

Check two things and no more:

- on round 2, each earlier `blocking` or `rule` finding: fixed; refuted, with
  evidence you checked yourself; or still there. On round 3 (the last review),
  check only the points named in the owner's ruling on round 2;
- whether the fix broke something that worked.

Anything else you come across is a note, except a lost or damaged record or
a broken declared security, permission, isolation or recovery requirement.

Write `{SESSION}/review.md`: one line per checked item with its outcome, then
your findings. If one still blocks, end with one short case with its numbers,
traced through accepting the rebase as it is and (on round 2) fixing it or
changing the plan.

{FINDINGS_FORM}
