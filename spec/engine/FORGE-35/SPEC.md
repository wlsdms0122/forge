# FORGE-35: Agents and their sessions

Status: accepted
Supersedes: FORGE-21
Release: 0.21.0

## Summary

A run speaks with an agent through a session: a conversation that one of Forge's backends holds with a model. `invoke` opens a session, `agent` sends it a turn, and a session may have a name, under which its conversation goes on after the run. This spec says what the two verbs take and answer, how an invoke's declared settings reconcile with a kept session, who speaks through a named one at a time, and how what is kept is read and dropped.

## Motivation

A command can start an agent and hand back what it said. It cannot let two turns with a step between them stand in one conversation, or let a run tomorrow go on where the one of today stopped, whichever program the agent is. Two runs that reached for one conversation at once would each write into the other's. Whoever holds the conversation past the run has to be the daemon. And when the workflow that owns a named session changes its model, effort, permission or compaction settings, Forge reconciles the session to those declared settings instead of freezing the session at creation time.

## Rules

### Opening a session

`invoke` opens a session and calls its body inside it. It returns what the body returns, and fails with the failure of the body.

| parameter | type | left out |
|---|---|---|
| `model` | `String?` | on a new session: `[session] default_model` ([FORGE-28](../FORGE-28/SPEC.md#the-configuration)), or else the one backend there is with its own model; on a kept session: the session's own |
| `effort` | `String?` | on a new session or when changing provider: the backend's own; on a kept session of the same provider: the session's own |
| `permission` | `String?` | on a new session: the agent's own settings stand; on a kept session: the session's own |
| `env_extra` | `Dictionary<String, String>` | no variable |
| `cwd` | `String?` | the working directory |
| `session` | `Forge.Session?` | a session of the invoke's own |
| `on` | `Forge.Events?` | no handler ([FORGE-33](../FORGE-33/SPEC.md)) |
| `compact`, `compact_mode` | `Forge.Compaction?`, `Forge.CompactionMode?` | on a new session: `auto`; on a kept session: the session's own ([FORGE-34](../FORGE-34/SPEC.md)) |
| [`timeout`](../FORGE-3/SPEC.md#a-timeout) | `Double?` | no limit |
| `body` | `() throws -> some Result` | |

- `model` is `<provider>` or `<provider>:<model>`. The provider is the name of a backend in the configuration, without a `:`, and the model is handed to it as it is written. A provider of no backend, and a `model` left out on a new session while neither `[session] default_model` is set nor there is exactly one backend, is refused with `BackendNotRegistered`.
- `effort` is handed to the backend as it is written: `--effort` on `claude` and `agy`, `-c model_reasoning_effort=...` on `codex`, and `reasoning_effort` in the request body on `openai-compat`. Forge holds no list of levels and leaves what one means, and whether the model takes it, to the backend.
- `env_extra` is set over the environment of the agent. `cwd` is the directory it runs in, a path as [that of a `shell`](../FORGE-3/SPEC.md#running-a-command) is. The body may make the folder, so it is looked for as each turn begins, and a turn without one fails as an agent that cannot be started.

What an invoke is refused for is found before its body begins. A setting that says nothing, an empty `effort`, `permission` or `cwd` and a `model` with nothing before or after its `:` among them, is refused with `AgentValidationError`.

### What the agent may do

`permission` is a name. The configuration says what the name is on each kind of backend, in that backend's own words, and Forge hands the words over as they are. How the backend holds its agent to them is the backend's. `read`, `write` and `full` have words for every kind with nothing configured. A name without words for the backend of the invoke is refused with `AgentValidationError`.

Where a backend has Forge run the commands of its agent, the words are the commands that may run, and an invoke without a `permission` has none run. A command that may not run is answered to the agent as a call that failed, and does not fail the turn.

### A turn

`agent` sends a prompt to the session around it as one turn, and returns the text of the turn's last answer.

| parameter | type | left out | |
|---|---|---|---|
| `prompt` | `String` | has to be handed | what the agent is sent |
| `attachments` | `Array<String>` | none | [the files it goes with](#attachments) |

An agent that answers again once work it left behind is over has given its last answer then. A `claude` or an `agy` agent may end its turn without a text, and the text is then empty. What the agent says before its last answer is no part of the value.

Forge hands the prompt over as it is written, whatever it begins with and whatever it names. What a backend makes of a text it has a use for, as `claude` does of a command at the beginning and of a path after an `@`, is the backend's, and [the words of a permission](#what-the-agent-may-do) are what keeps an agent from it. A turn that goes with [a summary of Forge's](../FORGE-34/SPEC.md#session-renewal) begins with the summary, so a command at the beginning of its prompt is none to the backend.

**Note.** `claude` 2.1 was seen to read the file a prompt names after an `@` for an agent without a single tool, in whatever folder the file is, and to leave it unread for one whose words are `--disallowedTools` and `Read(//**)`. It matters where a prompt holds what somebody else wrote.

A session is around the statements of its body, and those of what the body calls and dispatches. It is not around a piece of a fan-out or a handler of a tool. An `agent` with no session around it is refused with `AgentSessionMissing`.

A turn fails with one of these:

| type | |
|---|---|
| `BackendNonzeroExit` | the backend refused the turn. `exit_code`, `stderr` and `stdout` stand beside the type, and a `catch` takes it as `nonzero_exit` with the three. An agent whose program cannot be started is one that exited with 127, and an endpoint that answered with an HTTP status below 500 that is no success has it as the `exit_code` |
| `BackendUnavailable` | the backend could not be reached, or its endpoint answered with an HTTP status of 500 or above. A `catch` takes it as `unavailable` |
| `BackendTimeout` | the backend did not answer in the time it is given |
| `IncompleteCompletion` | the model stopped before the end of its answer |
| `MalformedOutput` | an endpoint's model answered in another form than was asked of it, or with nothing |
| `BackendProtocolViolation` | the backend does not speak with Forge as Forge knows it to: its program ended well and did not tell a whole turn |

**Note.** A `BackendTimeout` is held by no case, since it takes minutes.

### The conversation

The turns of a session stand in one conversation, in the order they were sent. A turn that fails leaves the session open, and the next goes into the same conversation.

An agent may leave the conversation for an empty one in the middle of a turn, as `claude` does at `/clear`. Once that turn has ended well, the session goes on in the empty one. It is the same session, with its name and its settings, and it stands as one that has just been given its conversation: the time, the counts and the size [of its row](#reading-and-dropping-what-is-kept) begin anew, that turn not counted, its journal is cleared, and [both events of a session](../FORGE-33/SPEC.md#events-of-a-session) are due.

### Attachments

Each of the `attachments` is named by a path [as a workflow is](../FORGE-2/SPEC.md#the-path), and is read once, as the step begins. The kind of a file is told from its first bytes and not from its name. A file that is not there fails the step with `ResourceError`, and one of a kind the backend does not take with `BackendAttachmentUnsupported`, before any handler of the turn is called and before the turn is sent.

| kind | `claude` | `codex` | `agy` | `openai-compat` |
|---|---|---|---|---|
| PNG, JPEG, GIF, WebP | yes | yes | no | yes |
| TIFF | yes | yes | no | no |
| HEIC, BMP, PDF | yes | no | no | no |
| any other | no | no | no | no |

**Note.** Whether the model behind a backend can read what the backend takes is the backend's. A file of text is read into the prompt instead.

### Which session

`session` is a case of the enum `Forge.Session`:

| case | the session |
|---|---|
| `shared` | the one around the invoke, or one of its own where there is none |
| `named(name: String)` | the one of that name, made where none is kept |

A session of the invoke's own ends with it.

A name is one or more parts joined by `/`. A part is 1 to 250 of the characters `A` to `Z`, `a` to `z`, `0` to `9`, `.`, `_` and `-`, does not begin with `.` and does not end in `.json`. Names that differ only in case are one name, spelled in lowercase wherever Forge gives it. Any other text is refused with `SessionStoreError`.

**Note.** A name is what a program is likely to keep something about the session under. The length and the ending leave room for a file that is called by the part, with an ending of its own.

An invoke whose session is around it, by `shared` or by a name an invoke around it holds, joins it. Its body speaks through that session, its handlers are added, and no other setting of it is read.

### What a named session keeps

A named session is kept from the first turn that ended well in it, and goes on in any later invoke that names it, in any run and after any restart of the daemon.

- `model`, `effort`, `permission`, `compact` and `compact_mode` are the session's. A new session records the invoke's values (with `[session] default_model` when `model` is left out, and `auto` when `compact` or `compact_mode` is left out). On a kept session, any setting the invoke writes becomes the desired setting, and any setting left out keeps the session's own, except that `effort` left out while changing provider resets to unset.
- Where the resolved settings can continue on the existing conversation (same provider and kind, and the backend can continue the handle under the resolved permission), the session continues in place without renewing, and writes the updated settings to the record once a turn or compaction succeeds.
- Where the existing conversation cannot continue (the provider changed, a reload changed the provider's kind, or `agy`'s permission now names another `--agent`), the invoke schedules [session renewal](../FORGE-34/SPEC.md#session-renewal) before its first turn or `compact` step. An invoke that sends no turn leaves the session untouched.
- A session made without a `model` stays on its provider when later invokes leave `model` out. Where the desired provider is no longer configured, the invoke is refused with `BackendNotRegistered`.
- What is kept of the permission is its name. Its words are those the configuration has as an invoke takes the session up, and a name that has none for the desired backend is refused as a new one is.
- `cwd`, `env_extra`, `on` and `timeout` are each invoke's own.

The conversation itself is the backend's where the backend keeps one, and Forge's where it does not. Where the backend no longer has it, an invoke that takes the session up and finds it gone at its first turn renews the session from its journal (or starts an empty conversation where the journal is empty), and the turn goes again. Gone after a turn of the invoke, it fails the turn with `BackendNonzeroExit`, because the body has turns in it that a new one would not hold. A backend that cannot take a conversation up again refuses a named session with `BackendSessionNotKept`.

A record Forge does not know is taken for none by an invoke. It is not listed, and showing or holding its name is refused with `SessionStoreError`. A session no invoke has used for the days the configuration says is dropped along with its journal, one that is held or waited for excepted.

**Note.** No backend there is refuses a named session. How a record is written is the implementation's, and a day is longer than a case waits, so the last two rules are held by none.

### One at a time

One invoke holds a named session at a time, from before its first turn until its body is over, however it ends. Others wait in the order they came. The wait counts toward the `timeout` of the invoke that waits, takes no step slot, and ends with the invoke.

A piece of a fan-out, and a handler of a tool, that names a session held around it would wait for what waits for it, and its invoke is refused with `SessionStoreError` in place of waiting. Pieces that name a session no one around them holds take it in turn. Two runs that wait for each other's session wait until a `timeout` or a cancel ends one of them.

### Reading and dropping what is kept

| method | takes | answers |
|---|---|---|
| `session.list` | | `sessions`, a row for each kept session, sorted by name |
| `session.show` | `name`, a string | `session`, the row |
| `session.delete` | `name`, a string | the `name`, and `deleted`, which is `true` |
| `session.hold` | `name`, a string; `pid`, an integer; `command`, the command line as a string, empty where none is run | `session`, the row, once the name is held |

A row has these:

| field | |
|---|---|
| `name`, `provider` | |
| `handle` | an object, what the backend finds the conversation by, without anything said in it |
| `model`, `effort`, `permission` | the session's current values. Where none is set there is no `model` or `effort`, and `permission` is null |
| `created_at`, `used_at` | [when](../FORGE-19/SPEC.md#texts-and-moments) the name was given its conversation, and when that was last used. One that is cleared or lost with an empty journal is given anew, and a compaction or renewal with a summary gives none |
| `turns` | the turns that ended well since |
| `context_tokens` | the size of the conversation, where one is known ([FORGE-34](../FORGE-34/SPEC.md#size)) |
| `compact` | `"auto"`, `"none"`, or its limit as a number |
| `compact_mode` | `"auto"`, `"provider"` or `"builtin"` |
| `compactions` | how many times the conversation was compacted |
| `needs_session_start`, `needs_context_start` | whether the event is due ([FORGE-33](../FORGE-33/SPEC.md#events-of-a-session)) |
| `holder` | who holds the session, left out where no one does: `kind` `invoke` with the `run_id`, or `kind` `hold` with the `pid` and the `command` |
| `waiting` | how many wait behind the holder |

A name nothing is kept under, a text that is no name, and a deletion of a session that is held are refused with `SessionStoreError`. A request without a field its method takes is refused with `ProtocolError`. A deletion drops what Forge keeps (including the session's journal) and does nothing to the conversation a backend holds. The name then stands for nothing.

`session.hold` holds the name for a program outside the daemon. It waits in the line as an invoke does, is answered once it holds the name, and holds it until its connection closes.

## Interactions

What a workflow does around the turns and tool calls of a session is [FORGE-33](../FORGE-33/SPEC.md), and how a conversation is compacted or renewed is [FORGE-34](../FORGE-34/SPEC.md). That a meaning is the same on every backend and what cannot be done is refused is [FORGE-1](../FORGE-1/SPEC.md#backends).

## Alternatives considered

- **An id a turn returns and the next one takes.** Each workflow would keep the id itself, and nothing would keep two of them from speaking at once.
- **A separate `session.update` RPC and CLI command.** A workflow file already declares the desired settings of its session; reconciling directly from `invoke` avoids a second surface and keeps permission changes inside owner-authored workflow files.
- **Freezing a kept session to creation-time settings.** Editing an agent workflow's model, effort or permission had no effect until the session was deleted, losing its history.
- **Failing an invoke whose conversation is gone.** Every workflow that names a session would have to catch it and start over, which is what they all want.
- **Taking a prompt apart for what a backend would make of it**, to keep a file out or a command from running. Each backend has its own signs and adds to them, Forge would come after every one, and whoever wants what the sign does could not have it.
- **A verb that sends what a backend knows as a command.** Forge could not tell whether there is such a command, so it could not refuse one that is not there, and a prompt already takes it.
- **Staying in the conversation an agent left.** What was emptied would be back with the next turn, and nothing would say so.
- **Forge's own words for what an agent may do.** They would have to be the least the backends share, or mean another thing on each.

## Notes

**Note.** What an agent is told about itself, the tools it has and what it costs are the backend's.
