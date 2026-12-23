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
of `{TOPIC}/topic.kv`. Constructing a failing input is not by itself enough
to block: an "if left as is" finding blocks only when you show (1) it lies
within supported use (rare reachable cases included) — name the project
command, caller, file or plan clause showing supported use produces the input
(an input or setting only the review invented is a note) — or breaks an
explicit security, permission, isolation, data-integrity or recovery
requirement even if rare (cooperating operator unless `context.md` declares an
adversary), and (2) this layer owns handling it under the plan, project rules
or interface contract rather than a caller or external check ({CONTRACT},
"The plan"). A finding asking for another test names an independent
requirement-breaking implementation that existing related tests combined still
pass on. A finding
that proposes another way of doing something states the concrete gain (fewer slices, a kind of risk removed) and which sentence of the core
need it serves. When you write that something does not exist or is not
used, state what you searched.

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
