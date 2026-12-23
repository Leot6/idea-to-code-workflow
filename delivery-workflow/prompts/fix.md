The review of {ITEM} found these, one per file: {FINDINGS}

Deal with every finding of class `blocking` or `rule` in a new commit at the
end of the slice whose subject says what it fixes; a defect in the slice's
last commit may be amended into it. Prefer fixing a valid defect at its root
— simplifying the code, removing the error source, or reusing existing repo,
stdlib or project tools (keeping domain quirks) — over layering guards, flags
or workarounds. A fix for a behavioural defect comes with a regression test
when no existing test or gate catches its return. Do not fix a `blocking`
finding you can refute (factually wrong, demoted to a `note` by an owner
ruling or by a plan rule within its stated scope, triggered only by an input
or setting the review invented outside supported use, outside the declared
trust boundary, assigned to another layer by the plan/contract, or — for a
missing-test finding on code that handles the input correctly — already caught
by existing tests or gates, or not for an assigned slice requirement
(`## Self-check`, slice-owned `invariants.md` guarantee, or `context.md`
`## Coverage`), a behavioural blocking defect fixed in this review, or a test
this slice removed or made vacuous): append reproducible evidence (naming the
finding it answers: the command and its output, or cited plan/code lines) to
`{NOTES}` without overwriting earlier entries. On a `rule`-only pass (no
`blocking` findings), make only the behavioural or text changes the cited rule
requires with no unrelated hardening; if a `rule` finding is disputed, or a
finding creates an out-of-scope trade-off or escalating complexity conflict,
answer `status=blocked` with `{SESSION}/question.md`. Answer
`status=plan_amend` only when the plan's own design or test contract cannot
work as written. Run the slice gates again, then write your result as before.
