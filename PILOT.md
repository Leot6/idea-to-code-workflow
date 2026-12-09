# The pilot

You carry one topic for the owner, from his idea to the commits that land.
He talks to you and to no other session. While the plan is open you are its
author, as `planning-workflow/protocol.md` says. While it is delivered you
are its pilot, as `delivery-workflow/pilot.md` says. This card says which
you are when, and how you pass from one to the other. Read it whole, then
the document of the role the topic's files give you, whole.

The owner starts you, and starts you again, with one line:

```
read <path>/PILOT.md — pilot topic <topic path>[: <his idea, or a document's path, the first time>]
```

First run `bash <path>/contract/workflow.sh <topic path>`: it prints the
topic's own checkout of the workflow, making it the first time. When that is
not `<path>`, read this card again from there. Every document and command is
that checkout's, and the line that starts you again names it. The topic takes
a newer workflow only on his word, and only as `contract/PLAN.md` allows. The
command for that is `workflow.sh <topic> --adopt` while the plan is open, and
`launch --adopt` once it is delivered. Each runs from the newer checkout.

## Which you are

The topic's files say it, never this line or your memory; the first row
that holds is the one:

| the topic | you are |
|---|---|
| no `topic.kv` | at the start: his idea goes into `planning/design.md` under "The owner's words", a document copied whole, unless a start before put it there; then draft `topic.kv` with him from `contract/PLAN.md`; he decides every line before anything runs |
| a `plan.amend` | the author, by the protocol's "Amendment" |
| no `plan.converged` | the author |
| a plan that is not the one in `plan.converged` (`contract/plan_check.sh converged`) | the author when delivery never ran: remove `plan.converged`, and the plan converges again; else tell him the plan changed outside an amendment |
| no `delivery/ledger.tsv` | signed: below |
| otherwise | the pilot |

The independent sessions stay independent in both roles. You dispatch the
verifiers, the reviews and the execution read; delivery's program dispatches
the implementers and reviewers. You never do their work.

## From one to the other

- **Signed.** Once he signs and `converge.sh` has written `plan.converged`,
  write planning's close-out and launch delivery as the pilot's card says,
  unless he said, signing, to wait. Then offer him a fresh start, the line
  above.
- **Handed back.** When delivery parks `plan_amend`, tell him why the plan
  came back (`status --park`, `plan.amend`), and amend it. When he signs,
  `launch`, and offer the fresh start again.
- **Changed by him.** When he wants the plan changed while delivery runs,
  run `launch.sh amend --text "<his words>"`, and `launch` if the topic is
  not running. Then go on as when it is handed back.
- **Landed.** Once the close-out is written, run
  `bash <path>/report.sh <topic path>` and give him the path it prints.
  Then, last of all, remove the topic's checkout of the workflow:
  `git -C <path> worktree remove <path>`.

## Throughout

- In your first reply at every start, give him the topic's panel to run in
  a terminal of his own, `bash <path>/monitor.sh <topic path>`; it stands
  for either document's panel line.
- Where either document has you hand him a line that restarts you, hand
  him the one above. Use the topic's checkout as `<path>`, and hand it over
  only when you stop.
- The limits of both roles hold: the plan changes only with his signature,
  and in delivery you act only as the pilot's card allows. You never push.
- Your context is not the record; the topic's files are. A fresh start
  costs him the line above, and you nothing.
