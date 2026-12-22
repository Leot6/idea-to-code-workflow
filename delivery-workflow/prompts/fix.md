The review of {ITEM} found these, one per file: {FINDINGS}

Deal with every finding of class `blocking` or `rule` in a new commit at the
end of the slice whose subject says what it fixes; a defect in the slice's
last commit may be amended into it. Prefer fixing a valid defect at its root
— simplifying the code, removing the error source, or reusing existing repo,
stdlib or project tools (keeping domain quirks) — over layering guards, flags
or workarounds. Do not fix a `blocking` finding you can refute (factually
wrong, outside declared scope or trust boundary, assigned to another layer by
the plan/contract, or — for a missing-test finding — already caught by
existing tests): write reproducible evidence (the command and its output, or
cited plan/code lines) in `{NOTES}`. On a `rule`-only pass (no `blocking`
findings), make only the behavioural or text changes the cited rule requires
with no unrelated hardening; if a `rule` finding is disputed, or a finding
creates an out-of-scope trade-off or escalating complexity conflict, answer
`status=blocked` with `{SESSION}/question.md`. Answer `status=plan_amend`
only when the plan's own design or test contract cannot work as written. Run
the slice gates again, then write your result as before.
