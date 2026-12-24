# Repair the final gates

Every slice is done and reviewed, but a final gate was red on the topic's last
commit, `{BASE}`, in a temporary checkout of that commit alone; its log is `{LOG}`. In `{CHECKOUT}`, with
`{PLAN}/context.md`, `{PLAN}/invariants.md`, any frozen file under `{PLAN}` they
cite by path, the rules file, {RULES}, the owner's rulings, {RULINGS}, and
`{NOTES}` if it exists (`## Done again from …` are owner instructions), fix
the cause in new
commits on top, each green on the slice gates (`{GATE}`), its subject saying
what it fixes and naming no slice (commit-message rules: {COMMIT_RULES}): the code made right, never a gate or a test
weakened. A cause outside `{CHECKOUT}`, such as a service the gate needs,
another repository or the machine, takes no commit and is not yours to
change: ask the owner. Read `{LOG}`, and the output of a build or test you
run yourself, which you send to a file in `{SESSION}`, only for the exit code
and the lines that say what failed. Append what you found to
`{SESSION}/notes.md` (keep earlier entries if it already exists), then
`{SESSION}/result.kv`: `status=done`;
`status=blocked` with a question for the owner in `{SESSION}/question.md`, as
Why, How and What, led by one short case with its numbers, in plain words,
traced through each option to its result and its cost; or
`status=plan_amend` with why the plan must change in `{SESSION}/amend.md`.
