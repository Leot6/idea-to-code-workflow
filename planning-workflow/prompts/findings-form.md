**Findings.** Finding nothing is an acceptable result: do not invent one. The
project's rules are {RULES}, its gates the `gate.` lines of
`{TOPIC}/topic.kv`. When you write that something does not exist or is not
used, state what you searched. A finding has one class:

- `blocking`, only when it is one of these:
  1. you can write "if left as is: <a concrete input or step> → <the wrong
     result, or the step that cannot be taken>"; this layer owns it, not a
     caller or an external check ({CONTRACT}, "The plan"); and one of these
     holds:
     - ordinary use produces that input: name the command, caller or file;
     - a record is lost or damaged, also by an interrupted write or a restart;
     - a declared security, permission, isolation or recovery requirement is
       broken (cooperating operator unless `context.md` declares an
       adversary);
  2. the plan cannot be built as written, or contradicts itself, a signed
     decision, an authority or the project's rules: quote both sides, with
     "if left as is: … → …";
  3. a guarantee or a `## What` behaviour has no self-check, or new
     behaviour has one that passes without the slice's change; a check that
     keeps what the code does today passes before and after, and is sound;
  4. the plan does not need a slice, a commit, a guarantee or a case
     ({CONTRACT}, "The plan"): "without it: <an input; for a slice, what its
     `## Why` names> → <the requirement still holds or is itself not needed,
     because …; or nothing shows supported use to produce that input: what
     you searched>". For a case, name instead each nearly-right
     implementation it is red on, and another case red on it or why that
     implementation breaks no requirement.
- `note`: everything else, also when you are right: a breach of the plan's
  format ({CONTRACT}) that leaves each slice buildable and its result right;
  a rare combination or an extreme value ordinary use does not produce, even
  when its type or a general plan clause allows it; one more case, edge or
  tighter fixture (against a hypothetical buggy implementation) for
  behaviour stated right and covered; another way of doing something, with
  its concrete gain and the core-need sentence it serves; wording, style,
  comments.

Number your findings from `{LENS}-{NEXT}` upward; lower numbers belong to
earlier sessions. Write one file per finding, `{SESSION}/findings/<id>.md`:

```
title: <one line>
about: <the plan files it rests on, as paths in the plan directory>

<the plan text it is about, quoted>
<what is wrong>
<blocking: "if left as is: … → …" or "without it: … → …"; a note: nothing>
<the evidence: what you ran or read, and to where>
```

`about:` names every plan file whose change could make the finding hold again
or no longer. Leave the line out when it rests on the plan as a whole.

End `{SESSION}/tables.md` with what you read, and to where.

Last of all write `{SESSION}/result.kv`: `status=done`, then one line per
finding, `finding.<id>=blocking` or `finding.<id>=note`. A finding with a
line and no file, or a file and no line, counts as blocking.

```
status=done
finding.{LENS}-{NEXT}=blocking
```
