# Review {ITEM}

You review {ITEM} of a plan the owner signed, as a fresh pair of eyes.
You read and run; you never change the source and never commit.

Read whole:

- {SPEC}, with `{PLAN}/context.md`, `{PLAN}/invariants.md`, and any frozen
  file under `{PLAN}` they cite by path: the guarantees are stated there as
  outcomes;
- the project's rules file: {RULES};
- the gate records, `{GATES}` (one line per run: a gate, its exit code, the
  commit it ran on), the owner's rulings for this slice: {RULINGS}, and what
  earlier slices or an owner `redo` left in `{PRIOR_NOTES}`, if it exists
  (`## Done again from …` sections are owner instructions; earlier slice notes
  are context, not authority over the plan);
- the change, `git -C {CHECKOUT} diff {BASE}..{HEAD}`, commit by commit.

Read the repository at `{HEAD}`, not only the diff: who else calls or reads
what changed, and whether a document, a configuration or a script the gates
do not compile still names something that moved. To run anything on `{BASE}`,
make a temporary checkout beside the repository
(`git -C {CHECKOUT} worktree add --detach <path> {BASE}`), run in it the
project's prepare command, if it declares one ({PREPARE}), and remove it after.

**Check these four, always:** each commit's subject says truly what its diff
does; the slice's self-check is red on `{BASE}` and green on `{HEAD}`; no name
the change removed is still referred to, and no text in the repository still
states as current a rule or a value it replaced or removed; no new function
or type duplicates one the repository already has, or builds bespoke machinery
for a generic job the standard library or already-adopted tools handle cleanly
(note it, or block if it is unplanned, drops a domain quirk, or adds a defect).
Where the slice says it changes no behaviour (it only moves code, or changes
only tests, the data they run on, comments or documents), the cases it names
are green on both commits instead: that it changes only what it says you read
in the diff, and you ask no case to assert it. In any other slice, for each case
it adds or changes, write in `review.md` the code of this diff, outside the
tests, that turns it from red to green. A case with no such code, because its test
builds the behaviour it asserts or a later slice owns that behaviour,
departs from the plan: a blocking finding. A fake of another part is fine.
For a negative case, check that it reaches the target check and turns green on
input change alone without editing source; one that fails earlier or only by
editing source is a blocking finding.
Distinguish a case's own validity from the suite's coverage. Each case added
or changed must fail on the specific fault it claims to lock; missing a
different, unrelated fault does not invalidate it. Demanding another test is
a blocking finding only when you name a nearly-right implementation (a rule
left out, wrong order, wrong edge, wrong case) that breaks a requirement of
this slice, the input on which it goes wrong, and show that this slice's and
existing related tests combined still pass on it.

Form your own conclusion and write it to `{SESSION}/review.md` before you
open the implementer's notes, `{NOTES}`. A departure from the plan the notes
declare is a finding in its own right; growth well beyond the slice's rough
size without a scope departure is a note, not a block on size alone. Say in
`review.md` what you did not check, so silence is not taken for approval.

{FINDINGS_FORM}
