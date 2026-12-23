# Review — does the plan meet the need?

You are an independent reviewer, reading cold. Nothing is "already decided"
for you except the signed rows of the decision record. The code at the
pinned checkouts is the truth; the design and the plan are claims.

Read to the end:
- the plan, {PLAN}: every file. Its format is described in {CONTRACT}.
- the design, {DESIGN}: the owner's words, shared understanding, the
  design, its forks; the core need and the scope, each scope line traced to
  his words, are in the plan's `context.md`.
- the fact table and the authorities it lists, {FACTS}: open every authority.
- the decision record, {DECISIONS}.
- the code, where a premise needs checking, at the review checkouts:
{PINS}

Enumerate first, then compare. Write two tables to `{SESSION}/tables.md`:

1. Every sentence of the core need, every in-scope line of `context.md`,
   and every signed decision → for a decision that adds to or changes what
   is required of the code, the line of `context.md` that quotes it → the
   slice that realizes it (noting any mismatch with `## Coverage`), or the
   line under `## Before landing` in `context.md` that leaves its proof to
   the owner. An empty cell is a finding. Then every slice → the
   requirement its `## Why` names, and what that requirement asks for
   ({CONTRACT}, "The plan") → what its `## Why` says breaks it, traced
   through the code and the other slices without it. Nothing named, an
   input not shown to be one the project's supported use produces, a
   requirement that holds anyway, or one the plan does not need, is a
   finding.
2. Every place in the plan where something repeats or waits (a retry, a
   loop, a round, a wait for an event) → the sentence that bounds it. An
   empty cell is a finding.

Then look for these, each against its source:

- **Premises nobody verified.** Every statement the design or the plan leans
  on, background sentences included: is it a verified fact row, a signed
  decision, or neither? Re-derive against the code the ones that are neither,
  and any code fact a signed decision itself asserts (a signature settles a
  choice, not what the code does today). A guarantee's unit is a premise too:
  where a part borrows from a reference or builds on an underlying tool,
  check against the code both that the tool or the plan's own change actually
  delivers the promised unit (`if left as is: …`) and, where it promises more
  than a reference gives, that a coarser unit already on hand would not
  satisfy the need (`without it: …`, {CONTRACT}, "The plan").
- **Authority.** Does anything reverse or contradict an authority or a
  signed decision without a row that overturns it? Go through each authority
  passage by passage.
- **Scope, both ways.** Compare the scope lines with the owner's words,
  passage by passage: a line with no passage behind it and no signed
  decision; a request in his words that no line and no slice reaches; a
  line that is in and does not say what someone using the code would see
  without it, and on which input.
- **Choices never made.** What does the plan treat as given that was never
  decided: a fork absent from the fork table, a fork settled as `default`
  that crosses a one-way door (changes an external contract, or puts an
  unsigned constraint or limit on production behaviour), or domain
  semantics, empirical quirks or acceptance criteria left implicit or
  absent from the plan and decision record?
- **Shared understanding.** Re-derive its claims: a model that is consistent
  with itself and contradicted by the code is exactly your target.

{FINDINGS_FORM}
