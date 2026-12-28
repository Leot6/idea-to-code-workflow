**Findings.** Finding nothing is an acceptable result: do not invent one.
A finding **blocks** only when you can write this sentence about it: "if
left as is: <a concrete input or step> → <the wrong result, or the step that
cannot be taken>". One for which you cannot is a note. Wording, style and
comments are never blocking. A finding that a slice, a commit, a guarantee
or a case is not needed ({CONTRACT}, "The plan") blocks too. For a case, it
names each nearly-right implementation the case is red on, with another
case red on it or why that implementation breaks no requirement; otherwise
it states "without it: <an input; for a slice, what its `## Why` names> →
<the requirement still holds or is itself not needed, because …; or
nothing shows the project's supported use to produce that input: what you
searched>". The project's rules are {RULES}, its gates the `gate.` lines
of `{TOPIC}/topic.kv`. Constructing a failing input does not itself block: an
"if left as is" finding blocks only when you show (1) ordinary use gives the
wrong result — name the command, caller or file producing this input in
ordinary use (a rare combination or extreme type-valid value not produced in
ordinary use is a `note`, even when the type or a general plan clause allows
it) — or a record is lost or damaged (including by an interrupted write or
restart), or it breaks a declared security, permission, isolation or recovery
requirement (cooperating operator unless `context.md` declares an adversary),
and (2) this layer owns handling it under the plan, project rules or interface
contract rather than a caller or external check ({CONTRACT}, "The plan"). A
wrong, missing or contradictory behaviour blocks when (1) and (2) hold; a
self-check finding blocks only when a guarantee or `## What` behaviour has no
self-check, or a self-check passes without the slice's change. For right,
covered behaviour, asking for another test case, edge or tighter fixture
(against a hypothetical buggy implementation) is a `note`, never blocking. A
proposed alternative states the concrete gain (fewer slices, a risk removed)
and which core-need sentence it serves. When you write that something does
not exist or is not used, state what you searched.

Your findings are numbered from `{LENS}-{NEXT}` upward, one number each:
the numbers below it belong to earlier sessions and are never used again.
Write one file per finding, `{SESSION}/findings/<id>.md`, its id the file's
name:

```
title: <one line>
about: <the plan files it rests on, as paths in the plan directory>

<the plan text it is about, quoted>
<what is wrong>
<blocking: "if left as is: … → …" or "without it: … → …"; a note: nothing>
<the evidence: what you ran or read, and to where>
```

`about:` names every file of the plan whose change could make the finding
hold again or no longer: a verdict on it stands while they and the pins are
as they are. Leave the line out when it rests on the plan as a whole.

End `{SESSION}/tables.md` with what you read, and to where.

Last of all write `{SESSION}/result.kv`, with one line per finding after
`status=done`: `finding.<id>=blocking` or `finding.<id>=note`. That line is
the finding's class; a finding with a line and no file, or a file and no
line, counts as blocking.

```
status=done
finding.{LENS}-{NEXT}=blocking
```
