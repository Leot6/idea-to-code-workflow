The review of the rebase found these, one per file: {FINDINGS}

Deal with every one. Fold each fix of a finding of class `blocking` or
`rule` into the commit it changes: the branch keeps the same commits, with
the same subjects, in the same order. A blocking finding you can show to be
wrong you do not fix: write the evidence that refutes it, the command and its
output, in `{NOTES}`. A note you fix the same way, or write in `{NOTES}` why
it stays. Then write your result as before.
