# runner — agent sessions

The runner starts, continues, waits on and ends agent sessions. It also
keeps what is machine-wide: how many sessions run at once, waiting out a
quota limit, notifications. Both stages dispatch their sessions through it.
A **session** is one role's interactive CLI in a tmux window, the same CLI a
person would start by hand. So a person can watch it.

It needs bash 4.4 or later, git, tmux 2.9 or later and perl. Both file
shapes are `contract/PLAN.md`'s: a kv file holds `key=value` lines.

## Commands

| command | what it does |
|---|---|
| `run.sh start <session dir> --topic <dir> --role <role> --backend <name> --model <m> --effort <e> --cwd <dir> --input <file> [--notify <command>]` | starts a fresh session, gives it the input as step 1 and waits for the step |
| `run.sh continue <session dir> --input <file>` | gives the next step to a session that finished its last one and is still alive, and waits for it |
| `run.sh wait <session dir>` | takes up again the wait for a step still in progress: after the caller itself was restarted, or after a step was handed back |
| `run.sh stop <session dir>` | ends the session; a start still waiting in line for it gives up |
| `run.sh peek <session dir> [--attach]` | prints the session's screen without attaching to it; `--attach` prints the read-only attach command instead. Exit 2 when the tmux session of that name holds another directory |
| `run.sh status` | the machine's panel: every backend's running steps against its limit, and until when a quota limit closes it. The panel also lists every live session with its topic, role and state, and its read-only attach command |
| `run.sh declares <backend> <key>` | prints what the backend's declaration says under that key; exit 1 when it says nothing |
| `run.sh ready <backend>...` | names each backend a session cannot start on here, and why: no declaration, or its `cmd.version` check failed or timed out. Exit 1 when one cannot; a declaration with no `cmd.version` is not version-probed, and `ready` does not test account login or model reachability |
| `run.sh notify <page\|info> <event> <message> [--notify <command>]` | sends one notice through the machine's notification command, or the one given: `page` when a person is needed, `info` otherwise. Exit 1 when nothing took it |

`start`, `continue` and `wait` return when the step has an outcome. They
print it and exit 0 for `done`, 1 for any other outcome; the caller reads
`outcome.kv`. Exit 2 is a refusal or a usage error.

A session's name is `<topic's name>-<session directory's name>-<checksum>`,
both names `[A-Za-z0-9_-]+`, the checksum the `cksum` of the directory's
path. tmux keeps the directory on the session, which the runner takes up or
ends by that name only while it holds the directory. One runner process
waits on a session at a time; a second is refused. The paths a session is
given are its directory, the topic's, its working directory, and the
runner's own. They are written into a launch line and a hook command, which
a shell parses. So they hold only letters, digits and `_ . / @ + , = : -`.

A session's environment starts from its tmux server's, and each pane clears
parent agent runtime variables before launching its CLI, even when reusing an
already running server. In a plain shell without parent agent session markers,
an explicit `CLAUDE_CONFIG_DIR` is preserved for that session; otherwise it is
unset. The locale the runner sets for its own text handling is never passed on.
Both `cmd.version` and `cmd.launch` run in non-interactive shells, so functions
or aliases defined only in interactive shell startup files do not run.

The input reaches the CLI as a file: the launch line carries the constant
message "Read and execute `<file>`", never the input's text. The runner types
into a session only at an empty input line of a session that is not working,
as literal text. The line's Enter is a key of its own, pressed once the line
is seen standing in the input line: a CLI reads keys that come together as
pasted text, and an Enter among them as a line break. When the input line
holds text the runner did not type and a client that can type is attached, a
person is typing there. Nothing is then sent, and the step is handed back as
`operator`.

## A session's directory

The caller names one directory per session. Everything the runner and the
session exchange lives there; nothing is written into the product
repository's work tree.

| file | written by | content |
|---|---|---|
| `input.<n>.md` | the runner, from the caller's file | the input of step `<n>`, plus the constraint every session is held to at a turn's end (`turn-end.md`) |
| `result.kv` | the session | the result of the step in progress |
| `result.<n>.kv` | the runner | step `<n>`'s result, moved aside before the next input is sent |
| `result.before-step-<n>.kv` | the runner | a result the session wrote after step `<n-1>` was complete and before step `<n>`'s input reached it |
| `outcome.kv` | the runner | how the latest step ended; `outcome.<n>.kv` once moved aside |
| `events` | the hooks | one line per prompt, tool call and turn's end the session reports |
| `session.kv`, `hooks.json` | the runner | its own record of the session, and the hook configuration rendered for it |
| `pane.log`, `screen.<t>.txt` | the runner | everything the pane printed, and the screen as it was when a step did not end `done` |

Of `session.kv` the panels read `state`: `starting`, `running`, `waiting` out
a quota limit, `held` after a step was handed back, `idle` between two steps,
`ended`. They also read `topic`, `role`, `backend`, `model`, `step`, the tmux
`socket` and session `name`, and the process identities that tell whether the
pane, or a runner waiting for a slot, still runs. And they read the two
clocks a step is held to. `step_t` is when the step began, moved on by any
time it was held (`held_t`, while it is). `quiet_t` is when the runner last
saw the session move, set while nothing moves and empty otherwise.

A session does one **step** per input: starting it is step 1 and each
continuation is the next. Only a session that finished its last step, is
still alive and did not fail can be continued. Otherwise the next step goes
to a fresh session. A failed step is never retried in the session that
failed it. That session is ended, and its caller reruns the step fresh, at
most three times.

In `events`, and in every file a program appends to, a last line with no
newline is not yet written and is not read.

## `result.kv` — what the session concluded

The last thing a session writes in a step. It holds `status` and the keys
the session's role defines; each stage's protocol lists them. A session that
cannot go on still writes one, `status=blocked`, and names the question
document it wrote for the owner. A result is valid when three things hold.
Every line that is not blank or a comment is `key=value`, its key a letter or
`_` and then any of letters, digits, `_`, `.` and `-`; the last line ends in a
newline; and `status` is set.

The result is the session's conclusion and nothing more. Whether the work is
right is for the gates and the review to say.

## `events` — what the session reports

The CLI's hooks run `hooks/event.sh`, which appends one line for each of
these events and never blocks the turn:

```
t=<seconds since the epoch> event=prompt sum=<8 hex digits>
t=<seconds since the epoch> event=tool
t=<seconds since the epoch> event=stop running=<n>
t=<seconds since the epoch> event=stopfail error=<class>
t=<seconds since the epoch> event=interrupt
```

A `prompt` is a line that reached the session, typed or a background task's
wake; `sum` begins the md5 of its text's bytes, `-` when there is none to
take, and the runner knows a line it typed by it. A `tool` is a tool call. A
`stop` ends a turn with `<n>` background tasks still running, shells and
sub-agents alike: each wakes the session for a whole new turn when it ends.
`-` when the backend does not list them. `stopfail` is a turn the API ended,
on a backend whose CLI reports one, with the class of the error; `interrupt`
is a turn a person stopped. A turn's end is the session's own: one a
sub-agent reports of its own turn, the payload naming it as `agent_id`, is
not written, so a sub-agent's failed call never ends its session's step.
After a turn's end the hook wakes the runner waiting on the session, on the
session's own tmux server: the end is seen at once, and the poll bounds
every other wait. Before a compaction on claude the hook appends nothing: it
prints what the summary is to keep (`hooks` below).

## When a step is complete

While the session is alive, a step is complete when two things exist. One is
a valid `result.kv`. The other is a turn's end with nothing left running in
the background, the last turn event since the input was sent, however the
turn ended: by itself, by the API, or by a person. A result alone is not
completion: the session may still change it, or a background task may wake
it for another turn. What a session did before a line reached it is not its
answer to that line. So events from before a step's input, a reminder or a
"continue" was typed are behind it. For the same reason, a step begins when
its input is typed, not when the caller asked for it.

Each look applies the rules of `lib/decide.sh`, in the order that file lists
them, and reads the screen only when they need it.

A session moves when a hook has reported since the runner's last look, or the
CPU of its process tree (exited children included) has. An unchanged screen is
not movement. On macOS, the runner's `ps` total can lose a child's CPU when it
exits (measured on macOS 12), so a long command of short processes can fail
idle if no look sees enough CPU and no hook reports. Nothing moving for 30
minutes fails the step. A step fails too when it takes more than 5 hours,
counted from when the runner began to wait on it. So a line the runner owes
and cannot type because the session never comes to rest is bounded too. The
time a kept session sits between two steps belongs to no step. Neither clock
runs while the session waits out a quota limit, while a step is handed back,
or while the machine sleeps.

What the screen shows is read as two captures a moment apart, and only what
both show is believed. What a session printed earlier stays above its last
input line and is not its present state; the table below says where a dialog
and the working text are looked for. The backend's own words for a stop (a
quota limit, an overload) count only beside an empty input line of a session
that is not working (a working session can print the same words), and only
when they appeared since they were last answered (an answered stop stays on
screen). While the runner owes the session a line, a stop's words belong to
the turn before that line: the line is typed, and the stop shows again if it
still holds. A screen that still moves when a turn ends is read again before
its stop is answered. A quota limit the CLI says it waits out by itself
(`sig.quota_wait`) is followed: one `info` notice, the step `waiting`. While
it waits and holds its slot, no other step starts on its backend, for
`quota_wait` at most. Its words gone or `quota_wait` passed hand the step
back.

## `outcome.kv` — what the caller reads

The caller reads this file and never the screen.

| key | value |
|---|---|
| `step` | the step's number |
| `status` | `done`, `failed`, `overloaded`, `operator` or `limit_unknown` |
| `reason` | for `failed`: `dead`, `idle`, `time_limit`, `screen`, `no_result`, `start` or `api` |
| `result_fp` | for `done`: `git hash-object` of `result.kv` when the step was judged complete |
| `screen` | for every status but `done`: the file holding the screen as it was |
| `cli` `measured` | for every status but `done`: the build the session runs on, and the build its declaration was measured on, when the declaration says them |
| `waited` | the seconds the step spent waiting out a quota limit |
| `t` | when, in seconds since the epoch |

`failed` is rerun in a fresh session. The other three are handed back with
the step unfinished and the session kept. `run.sh wait` takes the step up
again, typing first whatever line the runner still owed the session. `wait`
also takes up a step whose runner process was killed, whatever it was doing
when it died.

A result file whose `git hash-object` differs from `result_fp` was changed
after the session finished.

## A backend's declaration

One kv file per CLI: `runner/backends/<name>.kv`, or, for a backend private
to this machine, `<machine configuration's directory>/backends/<name>.kv`,
which is found first. Every screen text is an extended regular expression
tried against the screen at 220 columns. Each is measured on a live screen
and bound to the CLI build it was measured on. A text that was not measured
is left out: a pattern that never matches would claim a coverage the file
does not have. A value may write a byte as `\xNN`.

| key | value |
|---|---|
| `cmd.launch` | the launch line, parsed by the pane's shell, with `{model}` `{effort}` `{cwd}` `{topic}` `{session}` `{hooks}` `{runner}` `{prompt}` filled in. It carries the CLI's own flags for a session that never asks for permission, compacts its context at a set size and, on claude, keeps out of the product's auto memory, whatever the CLI's configuration on the machine says. On claude they list the tools a session may use and refuse the rest, so a tool sessions need is added there. On codex they allow everything. Neither enforces an OS write sandbox; read-only roles rely on their prompts and caller checks |
| `hooks` | the hook configuration's template, beside the declaration or among the runner's; `{RUNNER}` and `{SESSION}` are filled in per session. It runs `hooks/event.sh` with each event's kind: `prompt` for a prompt submitted, `tool` before each tool call, `stop` when a turn ends, and `stopfail` and `interrupt` where the CLI reports a turn the API ended or a person stopped. On claude it also runs before a compaction, `compact`, and prints what the summary is to keep: the details the session read or produced, which a summary otherwise drops |
| `cmd.version` `measured` | the command that prints the CLI's build, run in a non-interactive shell with host agent variables stripped when checking readiness or starting a session; any non-zero exit (not found, not executable, timed out, failed) refuses the start. Absent `cmd.version` leaves the CLI unprobed. `measured` is the build the texts below were measured on |
| `frame_settle` | seconds between the two captures; 0.4 when absent |
| `sig.input_line` `sig.input_empty` | the input line, and the input line when it is empty |
| `sig.working` `sig.retrying` | the session is working; the CLI is retrying on its own. Looked for from the last input line down and in the last line with text above it. Declared as the CLI draws the line and no looser, because what an idle session printed last stands in the same place |
| `sig.quota` `sig.overloaded` `sig.api` `sig.quota_wait` | the backend's words for each stop: a quota limit, an overload, an API error; and the CLI's own that it waits a quota limit out by itself |
| `sig.dialog.<name>` `act.dialog.<name>` | a dialog, by a text from the last input line down (its selection line is such a line), and the keys that answer it. The keys are pressed one at a time. The first declared dialog that matches is the one answered |
| `continue_text` | what is typed to make a stopped session go on; `continue` when absent |

When a CLI moves to a new build, check it before a topic relies on it. In a
new directory, start a throwaway session on that backend with a one-line
input that asks for a result file. Then continue it one step the same way.
Both steps must end `done`; then write the new build into `measured`. A step
that stops instead says why in its outcome, with the screen it stopped on.

## Machine configuration

`${XDG_CONFIG_HOME:-~/.config}/workflows/runner.kv`, a kv file outside every
repository: it is shared by every topic on the machine, and a notification
command may carry a secret address.

| key | meaning |
|---|---|
| `parallel.<backend>` | how many sessions may run on that backend at once, across both stages and every topic. When absent, `parallel` holds: 3 unless set here too |
| `notify.cmd` | the notification command, called as `<command> <event> <message>` and given 30 seconds. `NOTIFY_LEVEL` in its environment is `page` when a person is needed and `info` otherwise. `bark`, shipped in `notify/`, sends each notice to the Bark app; the first line of `bark.url` beside this file is its push URL. `run.sh notify info test hello` tries the command |
| any key of `defaults.kv` | the runner's numbers: the poll, the idle and time limits and the rest, each explained there |

What the machine shares at run time (the slots in use, and every tmux
server a session was started on) is kept under
`${XDG_STATE_HOME:-~/.local/state}/workflows/runner/`. Every
read-judge-write of it happens under one lock. The sessions run on a tmux
server of the runner's own, so a person's tmux is never touched. A changed
`tmux_socket` leaves a session on its server, where `run.sh status` finds it.

## Panels

`lib/panel.sh` draws every terminal panel of the workflow, each stage's
monitor and `run.sh status`, by the rules of layout its header lists. A
panel reads what other programs wrote and writes nothing. Every clock it
shows beside a limit is the clock that limit is checked against.
