# Rebase the topic onto {ONTO}

Every slice of this topic is done and reviewed. The target branch has moved,
and a plain rebase of the topic branch `{BRANCH}` onto `{ONTO}` stopped on
conflicts. You work in `{CHECKOUT}`; the branch was at `{BEFORE}`. Owner's
rulings in force for this landing: {RULINGS}.

Rebase it: `git -C {CHECKOUT} rebase {ONTO}`, or go on with the rebase that
`git status` shows under way, begun by a session before you; resolve each
conflict so that every commit keeps its intent. Fold a conflict's resolution
into the commit that met it. Do not merge commits, reorder them, or add a
commit that patches up afterwards: when you are done, the branch has the same
commits, with the same subjects, in the same order, on top of `{ONTO}`. Where
the topic's intent and the target's new change contradict each other, so
that one of them has to give way, that is the owner's to decide: abort the
rebase (`git rebase --abort`) and write the question to
`{SESSION}/question.md` as Why, How and What, led by one short case with
its numbers, in plain words, traced through each option to its result and
its cost.

Last of all write `{SESSION}/result.kv`: `status=done` when the branch is
rebased, `status=blocked` when you handed a question to the owner.
