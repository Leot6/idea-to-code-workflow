# WORKFLOW — the workflow, for an agent

Read this first when you run the workflow or work on it: what it is for, its
parts and where its state lives. `README.md` maps where each detail is
written.

## What it is for

For a larger change, the owner spends his time on the core logic and leaves
the rest to agents. Every page and document that introduces the workflow
leads with these three contributions: `intro.html` for people, `README.md`
as its summary.

- **Planning fills in the engineering detail.** An agent's plan drifts.
  Context limits and partial reading leave it with wrong facts about the
  code and steps that contradict each other. They also leave interfaces used
  in ways the code does not support, and decisions an implementer would have
  to guess. Without the owner dispatching anything, independent sessions
  check the plan. A verifier re-runs every fact. Three reviews ask whether
  the plan meets the need, how it can fail and whether it is put together
  soundly. An execution read checks that it can be followed. These checks
  run until the plan is consistent and ready to implement.
- **Delivery codes unattended for hours.** Agents push through the plan
  commit by commit. The project's gates run on every commit, and an agent
  that did not write the code reviews every slice. So a problem is found and
  fixed where it appears, instead of piling up under later work.
- **Every review is independent and automatic.** Each review runs in a
  fresh session without the author's conversation, so that context cannot
  sway it. Each role runs on the CLI and model `topic.kv` gives it, so one
  can implement and another review (say Claude Code and Codex). The
  workflow starts every review and routes its findings back: nothing is
  forwarded by hand.

The core need every part answers to: once the plan is complete, move on
efficiently. Only the checks that are necessary and sufficient; nothing that
does not matter may cause rounds of rework in planning or delivery.

## Four steps

1. **Plan.** The pilot, the one session the owner talks to, writes the idea
   up as a plan with him. Independent sessions check the facts it rests on
   and review it.
2. **Sign.** A program counts what is still open; at zero, the owner reads
   the plan and signs.
3. **Build.** A program takes the plan slice by slice: a session writes the
   commits, the project's gates check each one, an independent session
   reviews them. The pilot launches the run, watches it, and settles the
   stops that need no ruling of the owner's.
4. **Land.** The program rebases the topic branch onto its target and checks
   the commit that will land in a clean checkout. Once the owner approves, it
   fast-forwards the target to that commit. Without a pilot, the owner then
   runs `report.sh <topic>` for the topic's completion report.

## Four parts, one direction

| part | what it does | uses |
|---|---|---|
| `planning-workflow/` | an idea to a converged plan | `contract/`, `runner/` |
| `delivery-workflow/` | a converged plan to reviewed commits, landed once the owner approves | `contract/`, `runner/` |
| `contract/` | everything the two stages agree on: the plan's format, `topic.kv`'s keys, the two handoff files, the plan check and the anchor tool | nothing |
| `runner/` | starts and waits on agent sessions; how many run at once on this machine; quota waits; notices; the panels | nothing |

Roles, each given its backend, model and reasoning effort in `topic.kv`:
`verifier`, the plan reviewers `meta`, `red` and `arch`, the `execution`
read, `implementer`, `reviewer`. An amendment's one review, the `diff` lens,
runs as `meta`. The `conductor` is delivery's program, not an agent, and the
owner starts the `pilot` (`PILOT.md`), so `topic.kv` does not configure it.

## Where state lives

Everything about one topic is in its directory: `topic.kv`, the plan, the two
handoff files (`contract/PLAN.md`), each stage's files under `planning/` and
`delivery/`, and, once it lands, its completion report `report.html`. Its
commits are on the topic branch; the machine's runner directory keeps the
slots in use and the tmux servers its sessions run on (`runner/README.md`).

This repository holds no topic's state. Each topic runs from its own
checkout of it, fixed at the commit it was made with, so a commit here
reaches a topic only when the topic adopts a release (`contract/PLAN.md`).
