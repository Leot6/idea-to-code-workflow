# Repair the final gates

Every slice is done and reviewed, but a final gate was red on the topic's last
commit, `{BASE}`; its log is `{LOG}`. In `{CHECKOUT}`, with `{PLAN}/context.md`,
`{PLAN}/invariants.md`, the rules file, {RULES}, and the owner's rulings,
{RULINGS}, fix the cause in new commits on top, each green on the slice gates
(`{GATE}`), its subject saying what it fixes and naming no slice: the code made
right, never a gate or a test weakened. A cause outside the topic, such as a
service the gate needs, takes no commit. Read `{LOG}`, and the output of a
build or test you run yourself, which you send to a file in `{SESSION}`, only
for the exit code and the lines that say what failed. Write what you found to
`{SESSION}/notes.md`, then `{SESSION}/result.kv`: `status=done`;
`status=blocked` with a question for the owner in `{SESSION}/question.md`; or
`status=plan_amend` with why the plan must change in `{SESSION}/amend.md`.
