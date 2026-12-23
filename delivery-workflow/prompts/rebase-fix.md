The review of the rebase found these, one per file: {FINDINGS}

Deal with every finding of class `blocking` or `rule`. Fold each fix into
the commit it changes: the branch keeps the same commits, with the same
subjects, in the same order. Prefer clean root resolution over extra
workarounds. A fix for a behavioural defect comes with a regression test when
no existing test or gate catches its return. Do not fix a `blocking` finding
you can refute: append reproducible evidence (naming the finding it answers:
the command and its output, or cited code/plan lines) to `{NOTES}` without
overwriting earlier entries. On a `rule`-only pass, make only the changes the cited rule requires with no
unrelated edits; if a `rule` finding is disputed, answer `status=blocked`
with `{SESSION}/question.md`. Then write your result as before.
