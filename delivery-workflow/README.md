# delivery-workflow — from a signed plan to landed commits

Delivery turns a plan the owner signed into commits on the target branch.
For each slice an implementer session writes the commits, and the project's
own gates check each one; then a fresh reviewer session reviews them. At the
end the topic is aligned with the target and its final gates run. It lands
once the owner approves. A conductor drives it and keeps a ledger of every
step, so a run that stops for any reason goes on from where it was. It reads
the plan `contract/PLAN.md` defines and knows nothing of how that plan was
made.

| file | what it is |
|---|---|
| `protocol.md` | the commands, a run step by step, the gates, the reviews, every reason a topic parks and what the owner does, and what a program reads |
| `pilot.md` | the pilot's card: the session the owner hands a run to, which starts it, watches it and settles what needs no ruling of the owner's |
| `launch.sh` | the owner's and the pilot's commands: launch, stop, rule, amend, redo, ack, land, status, wait |
| `monitor.sh` | the topic's panel: where it stands, read-only |
| `supervise.sh` | keeps the conductor running and the owner told |
| `conductor.sh` | the run: the start check, each slice, the landing |
| `gate.sh` | runs the gates `topic.kv` declares and records each run |
| `prompts/` | every word a session gets: the implementer's and the reviewers' inputs, and the messages that go back to a session |
| `self-check.sh` | the programs against synthetic topics, sessions played by the runner's stand-in `run.sh`; its crash sections stop a conductor at any ledger row and start it again |

To deliver a topic whose plan has converged, tell a CLI session:

```
read <absolute path>/delivery-workflow/pilot.md — pilot topic <absolute topic path>
```

or run it yourself, and watch it:

```
bash <absolute path>/delivery-workflow/launch.sh launch <absolute topic path>
bash <absolute path>/delivery-workflow/monitor.sh <absolute topic path>
```

It needs bash 4.4 or later, git, perl and tmux, and what the runner needs
to run sessions.
