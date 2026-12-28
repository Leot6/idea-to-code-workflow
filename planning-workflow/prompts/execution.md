# Execution read

You are the implementer, arriving cold. You are about to build this plan one
slice at a time, unattended, and nobody will be there to ask.

Walk these slices, in this order:
{SLICES}

Some were walked before. For each of those, the copy of the plan its last
walk read, or that you walk it whole, and the gaps that walk filed under it:
{EARLIER}
For such a slice, judge those gaps first, and write again each that still
holds. Then read what changed since that copy (`diff -ru <copy> {PLAN}`) and
what the change touches; a slice you walk whole you walk as if for the
first time. A problem you find where
nothing changed is a gap all the same, with `pre-existing: yes` in its
header: the author records it under the slice's `## Known open`.

For each slice you have the planning-time evidence below. Later implementers
may also have notes and rulings and work in an evolving checkout; this read
deliberately happens before those exist:
- the slice, `{PLAN}/slices/<id>.md`
- `{PLAN}/context.md`, `{PLAN}/invariants.md`, and any frozen file under `{PLAN}` that they or the slice cite by path
- the project's rules file: {RULES}
- the project's gates:
{GATES}
- the product repository, at the review checkout:
{PINS}

A name that only another slice's file defines is, for you, undefined. The
plan's format is described in {CONTRACT}.

For each slice answer one question: **to build this slice, is there
something I would have to decide that is not a local matter of how to write
it?** Only six kinds count:

1. behaviour: what the code must do in ordinary use, to avoid losing or
   damaging a record, or under declared requirements that the slice leaves
   open (other rare or extreme edge cases are `blocking: no`);
2. an external contract: a format, an interface or a protocol others rely on;
3. an interface between slices: what this slice may assume of another, or
   must offer it;
4. order: which of two things comes first, when the two orders give
   results that differ in what the plan requires ({CONTRACT}, "The plan");
5. acceptance: how anyone tells the slice is done. For each case its
   self-check adds or changes, find the change in this slice that turns it
   from red to green, and the input of that change that carries each value
   the case asserts on; for one that keeps what the code does today, green
   before and after, find the wrong change it is red on. A case that needs a
   change or a value this slice does not have, or that passes only against a
   stand-in its own test builds, is a gap of this kind;
6. a name the plan uses and nowhere defines.

Where things are, how to write them, the syntax of a command, a line number:
none of these is a gap. Finding the place is your work.

When you have walked every slice, look across them once: search every slice
in `{PLAN}/order`, those you did not walk too, for each case name that more
than one slice's self-check declares. Two declarations of one case are sound
only when each says which part it asserts and the other holds the rest; two
that each claim the whole behaviour leave its owner open, a gap of the third
kind, filed under the later of them in the order.

Write one file per gap, `{SESSION}/gaps/<n>.md`, a document headed `slice:`
with the one slice it is filed under, the slice whose implementer would
stop, and `blocking: yes` or `no`: the question you would have to ask; the
plan text that should have answered it, quoted; which of the six kinds it
is; and, for a blocking gap, the sentence "if left as is: the implementer
stops at <a step>, or builds <the wrong result>". A gap blocks only when you
can write that sentence; one you cannot is `blocking: no`. A question the
slice's `## Known open` already answers, with a default, is not a gap. End
`{SESSION}/tables.md` with the slices you walked; for each case a slice's
self-check adds or changes, that change and that input, or that wrong change;
each case name more than one slice declares, with what each declaration
asserts; and what you opened in the repository, and to where.

Last of all write `{SESSION}/result.kv`: `status=done`, and as `gaps` the
number of files you wrote under `{SESSION}/gaps/`. A read whose number and
files disagree counts as open.

```
status=done
gaps=<that number>
```
