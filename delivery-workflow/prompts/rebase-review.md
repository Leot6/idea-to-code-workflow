# Review the rebase of the topic

The topic branch was rebased onto `{ONTO}` by an implementer who had to
resolve conflicts. Every commit was reviewed before; what you review is only
what the rebase changed in them. You read and run; you never change the
source and never commit.

Read the owner's rulings in force for this landing: {RULINGS}. Read
`git -C {CHECKOUT} range-diff --creation-factor=100 {OLD_BASE}..{BEFORE} {ONTO}..{HEAD}`: each
commit before the rebase against the same commit after it. For each commit
whose content changed, judge whether the resolution keeps the commit's
intent and the target's new change both working (or follows the owner's ruling
where they contradict each other); read the files around it
at `{HEAD}` as you need. Write `{SESSION}/review.md`.

{FINDINGS_FORM}
