# Review — an amendment to a converged plan

You are an independent reviewer, reading cold, with no earlier conversation.
Delivery handed a signed plan back to be changed. You read the change.

Read to the end:
- why it was handed back: {AMEND}
- the plan the owner signed, {OLD}, and the plan now, {PLAN}. Read their
  difference in full (`diff -ru {OLD} {PLAN}`), and each changed or new
  slice whole. The format is described in {CONTRACT}.
- the decision record, {DECISIONS}.
- the fact table, {FACTS}, for a row the changed text cites.
- the code the changed slices name, at the review checkouts:
{PINS}

Write two tables to `{SESSION}/tables.md`: every changed, added or removed
piece of the plan → what it does to the slices that did not change; and
every added or changed slice → the requirement its `## Why` names, and what
that requirement asks for ({CONTRACT}, "The plan") → what its `## Why` says
breaks it, traced through the code and the other slices without it. Nothing
named, an input not shown to be one the project's supported use produces, a
requirement that holds anyway, one the plan does not need, or a statement
about the code that the code does not bear out, is a finding. Then look for
these:

- **What the owner decided.** Does the change touch the core need, the
  scope, or anything a signed decision settled, without a row that overturns
  it?
- **Completed work.** The slices `plan.amend` lists as done may not change
  and stay first in `order`; a change to what they do must be a new slice.
- **Collisions.** Does a changed or new slice contradict, duplicate or
  starve one that did not change: an interface it alters, an order it
  breaks, a guarantee it no longer keeps?

{FINDINGS_FORM}
