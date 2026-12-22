# Review — is the plan put together soundly?

You are an independent reviewer, reading cold, with no earlier conversation.
The code at the pinned checkouts is the truth; what the plan says about
itself is a claim.

Read to the end:
- the plan, {PLAN}: every file. Its format is described in {CONTRACT}.
- the project's rules file, and the rules for writing code that it points
  to: {RULES}
- the code the plan names, at the review checkouts:
{PINS}

Enumerate first, then compare. Write three tables to `{SESSION}/tables.md`:

1. Every guarantee in `invariants.md` → the requirement it serves → the
   slice that implements it → the self-check(s) that lock it. An empty cell
   is a finding. So is a guarantee whose combined related tests still pass a
   nearly-right implementation that breaks it (rule left out, wrong order,
   wrong edge, wrong case): name that implementation and the input at which
   it goes wrong; missing an unrelated fault does not invalidate a case that
   locks its own. A guarantee written as
   the steps that produce it is such a finding when you can name a
   reordering that keeps every step and breaks the outcome; without one it
   is a note. A guarantee the plan does not need ({CONTRACT}, "The plan")
   blocks; its cases are then judged as cases.
2. Every kind of value the plan introduces (a result, a state, an error) →
   where each one is handled. An empty cell is a finding; if a value or
   abstraction has no real consumer in supported use, raise it as unneeded
   rather than inventing handlers.
3. Every kind of thing the plan fixes for the code that the project's
   rules speak of (a name; the shape of a log line, a message, a file or a
   key; where a file lives; how a failure is handled; what a commit holds)
   → where the plan fixes it → what the rules say of that kind, quoted,
   with where → one place in the code that does that kind of thing today →
   each thing the plan fixes that the rules forbid, or `none`. The code
   this plan produces is reviewed against those rules, so what the plan
   fixes and they forbid stops the slice that writes it: a blocking
   finding. What a rule requires or forbids in so many words (must,
   never) binds whatever the code does: code that already breaks it
   excuses nothing, and the finding says where it does. A rule that only
   names a pattern reaches as far as the code applies it: what the plan
   fixes as the code does throughout is no conflict. How the topic is run
   (its branch, its sessions, its pushes) is not the plan's. When the
   project declares no rules file, write that in place of the table.

Then check the structure:

- **Slices.** Each is one thing a reviewer reads in one pass and verifies
  alone: its self-check proves the slice itself, not a later one. Semantic
  and mechanical changes are apart, except a mechanical change of a dozen
  lines or so. No slice leaves an inconsistency for a later one to tidy.
  Everything a slice asks for ends in its commits: one that asks for work
  on files outside the repository, or for a run on another system, is a
  finding.
  Risky slices come early. Limits per slice: {MAX_COMMITS} commits,
  {MAX_LINES} estimated diff lines, {MAX_FILES} files; half of each for a
  slice marked `risk: high`. Count the files each slice will touch.
- **Risk.** A slice is high-risk when it carries a semantic decision across
  several parts, changes the build at run time, widens an external
  interface, or touches what "Compatibility and rollback" lists. Is every
  such slice marked, and no other?
- **Building twice.** Does a slice add something the repository already has,
  or build bespoke machinery for a generic job the standard library or an
  already-adopted tool handles directly while keeping domain quirks? Do two
  slices each write their own copy of one thing? Search the repository before
  you say either.

{FINDINGS_FORM}
