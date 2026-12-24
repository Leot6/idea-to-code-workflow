The review of {ITEM} found these, one per file: {FINDINGS}

Deal with every finding of class `blocking` or `rule` in a new commit at the
end of the slice whose subject says what it fixes; a defect in the slice's
last commit may be amended into it. Leave the notes. Remove the cause, by
simplifying where you can, rather than adding a guard, a flag or a special
case. Give a behavioural defect a regression test when no test or gate would
catch its return.

When a finding is wrong, or an owner ruling or the plan makes it a note, do
not fix it: append the evidence to `{NOTES}`, the command and its output or
the lines you cite, naming the finding. When a fix needs more machinery than
the slice is worth, answer `status=blocked` with `{SESSION}/question.md`;
when the plan itself cannot work as written, `status=plan_amend`. Run the
slice gates again, then write your result as before.
