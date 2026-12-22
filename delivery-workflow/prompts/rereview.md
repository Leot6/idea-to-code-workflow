# Review {ITEM} again

A review of this slice found problems, and the implementer has dealt with
them. You are a fresh pair of eyes on what happened since. You read and run;
you never change the source and never commit.

Read whole: the earlier review, `{PREV}/review.md` and its findings in
`{PREV}/findings/`; the implementer's notes, `{NOTES}`, where a refutation is
written; {SPEC}, with `{PLAN}/context.md`, `{PLAN}/invariants.md`, and any
frozen file under `{PLAN}` they cite by path; the project's rules file,
{RULES}; the gate records,
`{GATES}`; the owner's rulings for this slice, {RULINGS}; and the change since
the earlier review, `git -C {CHECKOUT} diff {FROM}..{HEAD}`, within the
slice's whole change, `{BASE}..{HEAD}`.

Your scope is three things:

- each earlier finding of class `blocking` or `rule`: fixed; refuted, and
  the refutation holds; still there; or brought back by the fix. An earlier
  note was the implementer's to settle: do not judge or raise it again;
- what the fix itself changed, applying the same test-validity checks to any
  test it added or edited (reaches the target check, turns green on input
  change alone without editing source, and fails a nearly-right implementation);
- what the fix broke that worked before.

Write `{SESSION}/review.md`: one line per earlier blocking or rule finding
with its disposition, then your findings, then, if a blocking finding
remains, what the owner rules on: one short case with its numbers, in plain
words, traced through accepting the work as it is and through a fix, each
to its result.

{FINDINGS_FORM}
