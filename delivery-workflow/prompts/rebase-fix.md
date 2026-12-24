The review of the rebase found these, one per file: {FINDINGS}

Deal with every finding of class `blocking` or `rule`, folding each fix into
the commit it changes: the branch keeps the same commits, with the same
subjects, in the same order. Leave the notes. Remove the cause cleanly rather
than adding a workaround. Give a behavioural defect a regression test when no
test or gate would catch its return.

When a finding is wrong, or an owner ruling makes it a note, do not fix it:
append the evidence to `{NOTES}`, the command and its output or the lines you
cite, naming the finding. When a fix needs the owner, answer `status=blocked`
with `{SESSION}/question.md`. Then write your result as before.
