# Idea-to-Code Workflow

**You focus on the core logic. Agents plan the details and write the code.**
**Claude Code and Codex work together, with no hand-offs by you.**

Built for larger feature changes:

- **Planning fills in the details.** Independent agents verify every fact
  and review the plan from three angles until it is consistent and ready to
  implement.
- **Delivery codes for hours, unattended.** Every commit must pass your
  build and tests and is reviewed by an independent agent during the build.
- **One model writes, another reviews.** Every review runs in a fresh
  session, free of the author's context, on the model you choose. Reviews
  start automatically; nothing is forwarded by hand.

No code reaches your main branch without your approval.

![The path of one change: you talk to the pilot, which writes the plan with you and runs delivery; only the plan passes between the stages, forward once signed and back when it has to change](figures/path.svg)

**[`intro.html`](intro.html) is the full introduction.** GitHub shows it as
source, so open your clone's copy in a browser.

## Quick start

You need bash 4.4+, git, tmux 2.9+ and perl, plus
Claude Code or Codex, signed in. To install the tools:

```
sudo apt install git tmux perl    # Ubuntu; bash is already there
brew install bash tmux            # macOS; git and perl are already there
```

On macOS, put Homebrew's `bin` before `/bin` on `PATH`, so `bash` is the new
one. To be told on your phone when a run needs you, use the Bark app: put its
push URL in `~/.config/workflows/bark.url` and `notify.cmd=bark` in
`~/.config/workflows/runner.kv`. Make a directory for your change, open your
agent CLI in it, and send:

```
read <path>/PILOT.md — pilot topic <topic directory>: <your idea in a paragraph, or a document's path>
```

`<path>` is your clone of this repository. The agent that answers is the
pilot; it walks you through the rest and gives you the command that opens
the topic's live panel, which follows it to the landing. A rough idea is
enough: the pilot settles the rest with you. An idea discussed elsewhere is
ready once you can say what must be true when it is done, what must not
change and what is out of scope. Send the line in that session, or in a new
one with its document, naming the options you rejected and why.
Without a pilot, `bash <path>/report.sh <topic>` writes a landed topic's
completion report.

## For coding agents

| to | read |
|---|---|
| act as the pilot of a topic | [`PILOT.md`](PILOT.md) |
| understand the workflow and its parts | [`WORKFLOW.md`](WORKFLOW.md) |
| change this repository | [`AGENTS.md`](AGENTS.md) |
| the plan's files and the topic's settings | [`contract/PLAN.md`](contract/PLAN.md) |
| planning, delivery and agent sessions | [`planning-workflow/protocol.md`](planning-workflow/protocol.md), [`delivery-workflow/protocol.md`](delivery-workflow/protocol.md), [`runner/README.md`](runner/README.md) |
