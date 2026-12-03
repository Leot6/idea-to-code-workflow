# planning-workflow — from an idea to a signed plan

Planning turns a rough idea into a plan the owner signs. The author is the
session the owner talks to, and it writes the plan. What it cannot judge
itself is judged by others. Independent sessions re-check the facts the plan
rests on and review it from three angles. A program counts what is still
open, and the owner reads the plan and signs. The plan it produces is the
one `contract/PLAN.md` defines, and nothing here knows what happens to it
afterwards.

| file | what it is |
|---|---|
| `protocol.md` | what the author does, stage by stage, and what a program reads from its files |
| `prompts/` | the fixed input of each independent session: the verifier, the three review lenses, the amendment's review, the re-read, the execution read; and the extra piece some get, how a finding is written |
| `templates/` | the files the author writes: facts, design, decisions, a brief, a close-out |
| `dispatch.sh` | sends one independent session through the runner and waits for it |
| `converge_check.sh` | the convergence gate: five readings, all 0 before the owner is asked to sign |
| `converge.sh` | records the owner's signature as `plan.converged` |
| `monitor.sh` | the topic's panel: where it stands and what it waits for, read-only |
| `self-check.sh` | the programs against synthetic topics |

To start a topic, the owner writes `topic.kv` in a new topic directory and
tells a session:

```
read <absolute path>/planning-workflow/protocol.md — start topic <absolute topic path>: <the idea in a paragraph, or a document's path>; do not summarize; do not stop for confirmation before the first point the owner is needed; stop there
```

It needs bash 4.4 or later, git and perl, and what the runner needs to run
sessions.
