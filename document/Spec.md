# Workflow Spec

A workflow is a Warp program. It is written in YAML in the notation of the Warp YAML front end (`warp-frontend-yaml`, its README), which turns it into a canonical document that the Warp runtime loads, builds and runs. The language itself, its constructs, types and standard vocabulary, is the Warp specification's. This page says what Forge adds: how a workflow file is laid out, and the verbs a workflow writes, which Forge's library declares over the native procedures the daemon lends a run.

## The file

A workflow is a file written in the YAML notation, and its path is its identity: `workflow dispatch bot/review.yaml`, a `dispatch` verb, a schedule and a policy entry all name it so. An absolute path names its file as written; a relative one names the file under the working directory (`[directory] working`). The files a workflow reads, prompts and scripts, are named the same way. A policy matches the path as written, so a path with an empty, `.` or `..` part is refused. The daemon keeps no list of workflows: a file is read when something names its path, and it is a workflow when it builds.

A workflow file is a program of its own. It declares the procedure `main`, `access: public`, which a run starts from, and may declare other procedures beside it, which `main` calls by name. The file is read using the library alone and built against the library, the natives under it and the standard vocabulary; a file that does not load, has no public `main` or does not build is refused to whoever names it, with `WorkflowValidationError` and the reason, and runs nothing. A file is read again when it changes. A workflow starts another workflow with `dispatch`, as a run of its own.

An inline spec, handed to `workflow.dispatch` or `schedule.create` in place of a path, is one procedure written as an object in the same notation, with no name. It is read the way a file is, as that file's `main`, and runs under the name `<inline>`. No file is read under that spelling, so a policy entry for `<inline>` grants inline specs only.

- **Inputs** are the procedure's parameters. A caller hands them by name. An input of an optional type (`String?`) may be left out, and the daemon hands it null; any other input must be handed. JSON tells no integer from a whole `Double`, so a caller's `30` or `30.0` is a `Double` where the input declares one.
- **The result** is what the procedure returns, and the run answers that value as it is. A workflow that answers with named parts returns a struct or a dictionary. A run that fails returns nothing and answers its failure. The value leaves the daemon as JSON, so a value JSON cannot hold, a procedure or a dictionary two of whose keys are spelled as one text, fails the run with `UnwritableValue`.
- **Failures** the body lets out are declared under `failing`, as the language asks of any procedure.

An input with a value it takes when left out writes it under `default:`, as the front end reads it: the input reads `String?` to a caller, so the daemon hands it null when left out, and the body starts by settling the default.

```yaml
parameters: [ who: { type: String, default: world } ]
```

A workflow's `description:` and each input's `hint:` are prose the front end hands back beside the document: `workflow describe` prints the description and each input's hint.

```yaml
procedures:
  main:
    description: Says hello.
    access: public
    parameters: [ who: { type: String, hint: whom to greet } ]
    returns: String
    result: { format: "hello, ${who}", with: { who: { ref: who } } }
```

## The `Forge` library

The verbs are the procedures of Forge's library, a document in the front end's notation (`lib/Forge.yaml`) that the binary carries, the module `Forge`. A workflow that writes a verb writes `uses: [Forge]`. A verb is written by its short name, and its arguments by name, in any order; an optional one left out is null, and one with a default takes it:

```yaml
- let: listed
  value: { call: { procedure: shell, arguments: { command: [ls, -la], timeout: 30 } } }
- let: reply
  value: { agent: hello }
```

A verb may be written as a mapping of its name to its first argument where every other one is optional, as `agent` is above, and those are left out. A closure handed to a verb takes from the verb what its signature leaves out, so `invoke`'s body writes only what it returns and its statements. Every verb may run beside another in a fan-out.

Under each verb is the native procedure the daemon implements, `Forge.Native.<verb>`, which takes every argument by position, defaults settled. The natives and the structs they return, `Forge.Run` and `Forge.Origin`, are the module `Native`, declared in `lib/warp/Native.interface.warpt`. A workflow writes the library's verbs. One that names a native or one of those structs writes `uses: [Forge, Native]`, and a verb's short name then names two procedures, so the verb is written in full, `Forge.shell`.

A step is a call of a verb that reaches outside the program, from its native's start to its return or throw.

### `Forge.shell`

`shell(command: Array<String>, cwd: String?, env: Dictionary<String, String>, stdin: String?, timeout: Double?) -> String`, failing `nonzero_exit`, `timeout`. `env` defaults to an empty dictionary.

Runs `command[0]` with the rest as its arguments, holding one of the daemon's step slots for the whole run, and returns its standard output. `cwd` left out is the daemon's own, and `env` is set over the daemon's environment. A nonzero exit fails with `nonzero_exit`, whose details are `exit_code`, `stderr` and `stdout`. A command that cannot be started, as where no executable file is at its path or no directory at `cwd`, fails the same way with an `exit_code` of 127. A command still running after `timeout` seconds fails with `timeout`, whose details are `seconds`.

### `Forge.extract`

`extract(text: String, outputs: Dictionary<String, Any>) -> Dictionary<String, Any>`, const, failing `extract_refused`.

Reads the values `outputs` names out of `text` (see *Output extractors*) and returns them by name, with the whole text under `_raw`. It reaches nothing outside the run. A text that does not hold what `outputs` asks (a path that is not there and has no `default`, a regex that does not match, a value that does not coerce to its type) fails with `extract_refused`, which a catch may take. What `outputs` itself gets wrong (a dictionary that is no extractor, the key `_raw`, a path or a regex that does not parse, a `default` its `type` does not read) is the workflow's defect: it is refused before the text is read, and no catch takes it.

### `Forge.invoke`

`invoke(model: String?, permission: String?, env_extra: Dictionary<String, String>, cwd: String?, session: Forge.Session?, on: Forge.Events?, compact: Forge.Compaction, compact_mode: Forge.CompactionMode, timeout: Double?, body: () throws -> some Result) -> some Result`, failing anything. `env_extra` defaults to an empty dictionary, and `compact` and `compact_mode` to their `auto`.

Opens an agent session with these settings and calls `body` inside it; what the body returns is what `invoke` returns, so the body writes its `returns`. `model` is `<provider>[:<model>]`; left out, the one registered backend runs with its own model, and with more than one `invoke` fails with `BackendNotRegistered`. `cwd` and `permission` left out are unset; an empty string is refused. An `invoke` still running after `timeout` seconds fails with `timeout`.

`permission` names what the agent is let do. The instance's configuration says what the name is on each backend, in that backend's own words, and Forge hands them over as they are: how the backend holds its agent to them is the backend's. Left out, the backend's own settings stand. A name that says nothing for the backend of the `invoke` is refused with `AgentValidationError` as it opens. An OpenAI-compatible backend has Forge run its commands, so there the words are the commands Forge runs, and an `invoke` that leaves `permission` out has none run. `read`, `write` and `full` ship with the binary, and `[permission.<name>]` adds a name or says a shipped one anew (see [API.md](API.md), *Permissions*).

`session` is the session the body speaks through, a `Forge.Session`. Left out, it is one of the `invoke`'s own, which ends with it. `{ case: shared }` is the session of an enclosing `invoke` where there is one: the `invoke` joins it, and none of its settings are read. Where there is none it is one of the `invoke`'s own. `{ case: { named: { name: <name> } } }` is the session of that name, kept past the `invoke`. A name is path components of `[A-Za-z0-9._-]`, none starting with a dot, ending in `.json` or longer than 250 characters, joined by `/` (`slack/C123/1700000000.000100`), and whoever knows a name may use it.

- Where no session of that name is kept, the `invoke` makes one from its own settings. Where one is, the `invoke` continues its conversation, in this run or another, before or after a daemon restart, and the workflow does not tell the two apart.
- `model`, `permission`, `compact` and `compact_mode` are the session's: a kept session runs with the ones it was made with, and a later `invoke`'s are not read. What a session keeps of its permission is the name, and each `invoke` takes the meaning from the configuration its daemon has in force as the `invoke` opens the session (see [API.md](API.md), *Reloading the config*), so a name that says nothing any more is refused. `cwd` and `env_extra` are each `invoke`'s own.
- One `invoke` holds a session at a time, for its whole body. Another that names it waits in the order it came, holding no step slot, and its `timeout` counts the wait. An `invoke` inside a body that already holds the name joins it, and none of its settings are read, as with `shared`. A piece of a fan-out inherits no session, so pieces that name one session take it in turn. A piece that names a session an `invoke` around the fan-out holds is refused: that `invoke` waits for the piece.
- Spellings that differ only in case are one name, kept in lowercase.
- A record this version of the daemon does not know, one that does not say its permission among them, is taken for none: the `invoke` makes the session from its own settings, and the daemon logs `session.unrecognized`.
- The conversation is the backend's. Where the backend no longer has it when an `invoke` takes the session up, the name starts a new conversation with the settings it was made with, and the daemon logs `session.lost`. A conversation lost after a turn of the `invoke` fails the turn.
- A backend that does not keep a session past its `invoke` fails a named one with `BackendSessionNotKept`. The `claude` and `codex` backends keep them by the conversation's id, and an OpenAI-compatible one keeps the whole conversation in the session's record.

`on` is the handlers the `invoke` brings for the events of its session and of the turns its body sends, a `Forge.Events` that `events` makes. Left out, the `invoke` brings none.

A conversation grows with every turn, and each turn reads all of it. As an `invoke` takes up a kept session, before its first turn, the daemon compacts the conversation (a summary takes its place) in two cases: its size is past `[session] context_limit`, or it is past `[session] cold_compact_floor` and the backend's cache of it has expired, so the turn would read all of it at full price. Neither has a default, and one left out compacts nothing: with both left out, it is up to the backend. The size is what the next turn reads: what the last turn's final request read in, cached or not, and what it answered; a backend that reports none is not compacted. The turns of one `invoke` stand on one another, so the daemon leaves the conversation whole between them: a session without a name, which ends with its `invoke`, is never compacted by the daemon, and a body that grows a conversation calls the `compact` step where it can lose the turns before. `compact` says when the daemon compacts the session, a case of the enum `Forge.Compaction`: `{ case: auto }` (the default) at the daemon's sizes, `{ case: none }` never, or `{ case: { limit: { tokens: 300000 } } }` past a size of its own in place of `context_limit`. Like `model` it is the session's: a kept session keeps the one it was made with. A turn can compact the conversation too: the backend on reaching its own limit, or the prompt the turn carried (`/compact` to `claude`), and such a turn may end with no text. The daemon logs `session.compacted` with the reason: `limit`, `cold`, `turn` for one a turn did, or `requested` for one a `compact` step asked for.

Two compactions shrink a conversation. A backend may have one of its own: `claude` does (`/compact`), and `codex` and an OpenAI-compatible backend have none. Forge's works on any backend: a turn asks the conversation for a summary of itself (with the prompt the binary ships, or the one `[session] compaction_prompt` names), the session opens a new conversation on its backend, and the first turn that goes into it opens with the summary. A summary that fails leaves the session in the conversation it had, and `claude` and `codex`, which hold their conversations themselves, keep the request for the summary in it. The session, its name and its record stay as they were; `session_start` is not due again. `compact_mode` says whose compaction the session takes, a case of the enum `Forge.CompactionMode`: `{ case: auto }` (the default) the backend's own where it has one and Forge's where it has none, `{ case: provider }` the backend's own, which an `invoke` on a backend without one refuses, or `{ case: builtin }` Forge's. It covers the compactions the daemon and the `compact` step start; one a backend does during a turn is the backend's. `session.compacted` says which in `by`: `provider` or `builtin`.

The `claude` backend's cache stands for an hour. An OpenAI-compatible backend reports a size where its endpoint counts the request. The `codex` backend reads the size from the rollout file codex keeps for the thread under `CODEX_HOME` (`~/.codex` where unset), and reports none where it finds no such file.

A session no `invoke` has used for `[session] retention_days` is dropped, and its name then starts a new conversation. A session an `invoke` holds or waits for is not dropped.

`forge session list`, `show` and `delete` read and drop what the daemon keeps.

```yaml
- let: answer
  value:
    call:
      procedure: invoke
      arguments:
        model: claude
        body: { closure: { returns: String, result: { agent: hello } } }
```

### `Forge.events`

`events(session_start: (() throws -> Null)?, context_start: (() throws -> Null)?, turn_start: ((String) throws -> Null)?, turn_end: ((Forge.Turn) throws -> Null)?, tool_start: (isolated (Forge.ToolUse) throws -> Forge.ToolDecision?)?, tool_end: (isolated (Forge.ToolUse, Forge.ToolOutcome) throws -> String?)?) -> Forge.Events`, const.

A session's life has events, and an `invoke` may bring a closure, a handler, for each under `on`. `events` makes the `Forge.Events` that `on` takes from the handlers it is handed, each under its event's name and each left out where the `invoke` has none for it.

```yaml
on:
  call:
    procedure: events
    arguments:
      context_start: { closure: { body: [ { let: booted, value: { agent: boot } } ] } }
```

The handlers are the `invoke`'s, not the session's. An `invoke` that joins a session an `invoke` around it holds keeps that one's handlers and adds its own: for each event the handler of the `invoke` around it runs first, then its own. For `tool_start` a denial of either stands, the one around is asked first, and what it denied the joining `invoke` is not asked about; past that the joining one's decision is the call's, and the one around's where it returns `null`. A handler of a start that fails is the failure of both, and the joining one's does not run. A handler of an end runs whatever the one before it did, so the joining one's `turn_end` and `tool_end` come for every turn and call, one whose own start handler was never reached among them. Where both of an end fail, the failure of the one around is the event's, and the joining one's is logged as `session.handler_failed`. Where both `tool_end` return a text, the agent reads both, the one around's first, a blank line between them, and each `turn_end` is handed the unread texts of its own `invoke`. An `invoke` that has ended leaves no handler behind: one that takes up a kept session after it runs its own alone.

Forge sends a session its turns, so the events of the session and of a turn are Forge's own. Their handlers run steps as a body does, and an `agent` in one is a turn of the session. The turns a handler sends call for no handler of a turn's events.

Two events are the session's, and the body of an `invoke` cannot see them. The daemon calls the handler of one inside the session, before a turn, once the event has happened and no handler has run for it since.

- `session_start`: the backend opened the session. The session is new, with a name or without, or the conversation a kept one named was gone and it started over.
- `context_start`: the conversation holds none of the context the handler builds, what the agent must have read or done before the turns of a body mean anything to it. The session started, or the conversation was compacted, by the daemon or by a turn.

Where both are due `session_start` runs first. Where it is a turn that finds the conversation gone, they run as that turn goes again: `session_start` alone for a turn of a `context_start` handler, and both, after its `turn_start`, for a turn of the body. A kept session whose handlers ran does not run them again on the next `invoke`, so a workflow writes them once and does not ask whether the session is new. An `invoke` without a handler for one of the two sends its turns as they are and leaves the event due, and the next `invoke` that brings one runs it. A handler that fails fails the turn it ran before, and its event stays due.

Two events are each turn's, and their handlers run for every turn the body sends.

- `turn_start`: the turn is about to go, after the compaction and the session's handlers that were due before it. It is handed the turn's prompt. One that fails fails the turn before it goes, and the turn ends as a failed one.
- `turn_end`: the turn is over. Every turn `turn_start` came for has it, failed or not. It is handed a `Forge.Turn`: `prompt`; `failed`, `true` where the turn failed; `text`, what the turn returned, or the failure's message; `tools`, the tool calls the turn made, in the order they started, each a `Forge.ToolCall` of `use`, a `Forge.ToolUse`, `outcome`, a `Forge.ToolOutcome`, and `added_context`, what `tool_end` returned at the call and the agent was handed, or `null`, with `output` and `added_context` cut at 300 characters; and `unread`, an `Array<String>`, the texts the `invoke`'s own `tool_end` returned since the `turn_end` before and no agent is known to have read, whole and in the order they were returned. The list of the calls is read from the backend's record of the turn, so every backend gives it, `codex` among them, whether or not the `invoke` brings a tool handler. Where it brings one, the list of a `codex` turn holds the calls the handlers were called for, as they were told of them, and beside those the calls `codex` runs no hook for. A failed turn leaves no record, and its `tools` is empty. The `agent` step of a failed turn fails as the turn did, whatever its handler does; a handler that fails there is logged as `session.handler_failed`. One that fails after a turn that returned fails the `agent` step, and the turn stays in the conversation.

The agent of a turn calls tools, and its backend runs them inside its own process. Two events are each tool call's. Forge hands their handlers to the backend as the backend's own hooks, so it is the backend that calls them, for the tools it runs hooks for, a subagent's among them. A call it runs no hook for, such as a web search of `codex`, has neither event. `claude` and `codex` call both. An OpenAI-compatible backend has Forge run its tools, and Forge calls both around each. The two cover every process the backend starts for the session while the `invoke` holds it: the turns of the body, the turns a handler sends, and a compaction.

- `tool_start`: a tool is about to run, and waits for the handler. It is handed the `Forge.ToolUse` and returns a `Forge.ToolDecision`, `{ case: allow }` or `{ case: { deny: { reason: <why> } } }`, or `null`. A denied tool does not run, and the agent reads the reason where it would have read the tool's output. The decision goes to the backend as its hook's own. `tool_start` stands between the session's permission and the tool: a call it allows runs without asking for permission, one the permission does not let through among them. `null` decides nothing, and the call is held to the session's permission as it is without a handler. A hook of `codex` has no answer that allows a call, so on it an `allow` fails the turn with `BackendHookUnsupported`, and the tool does not run.
- `tool_end`: the call is over. Every call has it, whether its tool ran or not. It is handed the `Forge.ToolUse` and a `Forge.ToolOutcome`: `status`, a `Forge.ToolStatus`, which is `succeeded` where the tool did what it was called for, `failed` where it did not, and `denied` where `tool_start` denied it; and `output`, what the tool returned, or why it did not. A call the backend's own permission rules refused ends as a failed one, with the refusal as its output where the backend's record has it. A call still open as the backend's process ends has its `tool_end` then, with the end the record has of it, or as a failed one where the record has none. On `codex` those are the calls it runs no hook at the end of: a call it refused, a tool that erred, a command line that patches a file, and a command the agent left running.

What `tool_end` returns is a text for the agent that made the call, or `null`, which like an empty text says nothing. The agent reads it with the next request its backend makes of the model, beside the call's output and apart from it: the output stays what the tool returned. The tools an agent called at once are all over by that request, so a text returned at the end of the first waits for the last. A subagent reads what is returned at its own calls, and the turn's own agent does not see it; `subagent` of the `Forge.ToolUse` tells whose call it is. The text stays in the conversation, and what the agent makes of it is the agent's. `claude` takes it as the context a hook adds and `codex` as a `developer` message; an OpenAI-compatible backend is sent it as a `user` message, after the outputs of the calls made together, which opens by saying that the user did not write it.

Forge hands a text over with the answer that ends its call, a denial among them. Where the backend waits for no answer, as at the end of a call the permission rules of `claude` refused, a text for the turn's own agent goes with the next answer that ends a call of that agent. How much one answer carries is the backend's: `claude` reads 10,000 characters of it, counted in UTF-16 units, and `codex` and an OpenAI-compatible backend have no limit. Of the texts that wait, as many go as fit, in the order they were returned. A text longer than the limit is never handed over. Forge hands none over once the backend's process is over, and the turn waits for the handlers still running, so what one returns after that is unread. A text Forge did not hand over is unread. So is every text of a turn that failed, since Forge cannot say how far its agent read, and the conversation may hold such a text already, so an agent sent it again may read it twice. So is every text returned in a compaction, which is no turn. The daemon logs each as `session.context_unread`, `turn_end` is handed them, and none fails a turn. What goes unread in a turn a handler sends is handed to the `turn_end` of the next turn the body sends, and with no such turn it is in the log alone.

`codex` passes over a hook it does not trust and says nothing of it. So before a turn of an `invoke` that brings a handler of the two, Forge asks `codex`, under the settings the turn will run with, whether it would run Forge's hooks. Where it would not, the turn fails with `BackendHookUnsupported` and `codex` is not started on it: hooks are turned off, `codex` is older than 0.173.0, or the session's permission holds an option the question cannot be asked under (see [API.md](API.md), *Permissions*). The hooks a user or a project gave `codex` run beside Forge's as they would without them.

A `Forge.ToolUse` is one call of a tool: `id`, the backend's name for the call, the same at its start and its end, which tells it from the other calls of its turn and may name a call of another turn too; `name`, the backend's own name for the tool; `input`, what the agent called it with, as the backend holds it; `command`, the command line where the call runs one, or `null`; and `subagent`, `true` where a subagent made the call and `false` where the turn's own agent did. A backend tells of a call what it knows of it: the call is the one the backend ran, so an agent that reads a file with a command made a call that runs a command line, the calls a subagent makes are among a turn's only where the backend reports them, and `output` is empty where the backend holds none.

A handler of the two that fails fails the turn. The tool of a failed `tool_start` does not run, the call ends as a failed one, the backend starts no more tools and ends the turn, and the `agent` step fails with the handler's failure. Where more than one fails the first is the turn's, and the rest are logged as `session.handler_failed`.

A turn may use several tools at once, and their handlers run beside one another, so the two are isolated closures. A turn is as long as its handlers make it. The turn holds no step slot while a call of it waits for a handler, and holds one otherwise: it lets go of the slot as the first call starts to wait, and takes one again before the last is answered. A step in a handler takes a slot as any step does. A tool that runs beside a call that waits is not counted against the slots. In a run that is cancelled the handlers of the calls still open are called, and a step in one fails as cancelled.

The two are the backend's hooks, and a handler of one runs apart from the session: its turn is still going, and no step of the handler speaks to it: what `tool_end` returns is all the turn hears of it. No `invoke` is around the handler's steps, so an `agent` or a `compact` in one is refused as one outside every `invoke` is, and an `invoke` in it opens a session of its own, whose `agent` steps are that session's turns. The session the handler's turn belongs to cannot be entered from it.

### `Forge.agent`

`agent(prompt: String, attachments: Array<String>) -> String`, failing `nonzero_exit`. `attachments` defaults to an empty array.

One prompt turn in the session the enclosing `invoke` opened, holding a step slot. The value is the turn's last answer: a `claude` turn that answers while work it left in the background runs answers again once that is over. What the agent says and the tool calls it makes on the way to that answer are no part of the value: they go, as they happen, to whoever streams the run (see [API.md](API.md), `workflow.dispatch_stream`). Outside a session it is refused. A piece of a fan-out speaks to no session it did not open. A turn its backend refuses (a nonzero exit of the agent's CLI, an HTTP error below 500) fails with `nonzero_exit`, whose details are `exit_code`, `stderr` and `stdout`.

`attachments` are the files the prompt goes with, each named as a resource is: by an absolute path, or by one under the working directory. Forge reads them once, as the step begins, and hands the backend what they hold, so the agent needs no permission to read them. What a file is Forge tells from its first bytes and not from its name. A file that is not there fails the step with `ResourceError`, and one of a kind the backend does not take with `BackendAttachmentUnsupported`, before any handler of the turn is called.

| | `claude-cli` | `codex-cli` | `openai-compat` |
|---|---|---|---|
| PNG, JPEG, GIF, WebP | yes | yes | yes, where the model reads images |
| TIFF | yes | yes | no |
| HEIC, BMP, PDF | yes | no | no |

A file of text is no attachment: `resource` reads it into the prompt. What comes of a file of a kind the backend takes that it or its model cannot read is the backend's. The handlers of the turn's events are handed the prompt alone. `codex` takes a file by its path, so Forge writes what it read to a file of its own for the turn, and the model is told that path. A summary Forge's compaction makes is text, so the attachments before it are not in the conversation it opens. An OpenAI-compatible backend keeps the conversation in the session's record, its attachments with it, and sends them again and writes them again every turn, so without a `context_limit` such a session keeps growing.

```yaml
- let: seen
  value: { call: { procedure: agent, arguments: { prompt: What is wrong in this screen?, attachments: [shot/login.png] } } }
```

### `Forge.compact`

`compact() -> Bool`, failing `nonzero_exit`.

Compacts the conversation of the session the enclosing `invoke` opened, holding a step slot, whatever the session's `compact` says: it is how a workflow compacts a session it made with `compact: { case: none }`, or between the turns of one `invoke`. `true` once the conversation was compacted, and `false` where there was none to compact: no turn has gone into the session yet. Outside a session it is refused. The compaction is logged as `session.compacted` with the reason `requested`, and `context_start` is due after it as after any compaction.

### `Forge.dispatch`

`dispatch(path: String, inputs: Dictionary<String, Any>, timeout: Double?) -> Any`, failing `child_run_failed`, `timeout`. `inputs` defaults to an empty dictionary.

Runs the workflow at `path` as a run of its own, with its own policy check, slot and ledger, and returns the value the child returns, as it is. The child is checked against the policy as `cli:<this workflow's path>`, acts as `cli:<its own path>` from then on, and shares this run's root, `parameters` and correlator. The value reads as `Any`, so a parent reads a part of it through a cast. A child that fails at its work fails with `child_run_failed`, which a catch may take. A child the policy refuses, or one that faults or is cancelled, fails the parent past any catch.

A child dispatched from the body of an `invoke` has that `invoke` around it, as a step written in the body has: an `agent` of the child outside any `invoke` of its own speaks to that session, and an `invoke` of the child joins it with `{ case: shared }` or by its name, the handlers of both standing (see `Forge.events`), so the parent's `tool_start` decides on the tool calls of the child's turns too. An `invoke` of the child that leaves `session` out has a session and handlers of its own alone.

### `Forge.send`

`send(service: String, payload: Dictionary<String, Any>, timeout: Double?) -> Any`, failing `service_failed`, `service_unavailable`, `timeout`. `payload` defaults to an empty dictionary.

Hands `payload` to the registered service of that name and returns the object the service answers, as it is. Forge carries the two and reads neither: what a service takes and gives is its own. The work is the service's, so the step holds no step slot while it waits, as `dispatch` holds none for its child. The envelope the service reads names this run, as it does for a `service.send` (see [API.md](API.md)).

- A service that answers with an error fails the step with `service_failed`, whose message is the service's. So does one that answers with what is not an object, and the message says so.
- Where no service of that name is registered, or the one that held the payload is gone before it answers, the step fails with `service_unavailable`. Forge does not send the payload again.
- No answer within `timeout` seconds fails the step with `timeout`, whose details are `seconds`. Left out, the step waits as long as the run does.

A step that ends without the service's answer, its run cancelled or its `timeout` over, has the daemon tell the service that no one waits for it.

```yaml
- let: posted
  value: { call: { procedure: send, arguments: { service: slack, payload: { dictionary: { text: { ref: reply } } } } } }
```

### `Forge.resource`

`resource(content: String, inputs: Dictionary<String, Any>) -> String`. `inputs` defaults to an empty dictionary.

Reads the file at the path `content` and renders it as a template over `inputs`: `${name}` stands for the input of that name and `$${` writes `${`. A null input is written `null`, as the language's `format` writes it, and a name the inputs do not hold is refused with `ResourceError`. An input that must not be null is declared without `?`.

### `Forge.locate`

`locate(path: String) -> String`.

The absolute path of the file at `path`, which is not read. A path with no file behind it fails the run with `ResourceError`.

### `Forge.run`

`run() -> Forge.Run`, where `Forge.Run` is `{ run_id: String, root_id: String }`.

This run's id, and the id of the run that started the chain. The `run_id` is the one `forge workflow watch` takes, so a workflow that hands it on lets another program learn how the run ends.

### `Forge.origin`

`origin() -> Forge.Origin`, where `Forge.Origin` is `{ kind: String, id: String? }`.

What started this run, and the id of the schedule or caller where there is one. `kind` is `rpc` for a `workflow.dispatch` call, or the `origin` the caller hands; `schedule`, with the schedule id, for a schedule fire; and `workflow`, with the parent run id, for a run another run started, by a `dispatch` step or from its subprocess.

## Concurrency

Pieces of work run at once through `Standard.Concurrent.allKeyed` (or `all`), each piece an isolated closure. The front end completes a piece from its slot and the piece writes what it returns:

```yaml
- let: both
  value:
    call:
      procedure: Standard.Concurrent.allKeyed
      arguments:
        - dictionary:
            left: { closure: { returns: Int, result: 1 } }
            right: { closure: { returns: Int, result: 2 } }
```

## Output extractors

`extract` reads a text, usually what `shell` returned; every other verb speaks structured values already. The `outputs` argument is a dictionary from a name to an extractor. Shorthand (bare JSONPath):

```yaml
name: $.user.name
```

Full form:

```yaml
count:
  path: $.total
  type: int
  default: 0
```

Exactly one extractor:

| Field | Notes |
|-------|-------|
| `path` | JSONPath subset (`$`, `$.field`, `$.a.b`, `$.arr[0]`, `$.arr[-1]`, `$.arr[*]`, `$.obj.*`) |
| `regex` | the first capture group, or the whole match when the pattern has none; multi-line OK |
| `line` | 0-indexed (negative counts from end) |

Modifiers:

| Field | Notes |
|-------|-------|
| `type` | `string` (default) / `int` / `float` / `bool` / `json`, coerced to it. `float` is spelled in tens, `true` is no `int`, and `json` reads what `regex` or `line` found as the JSON it writes |
| `default` | fallback value when missing. A declared `default` (even `null`) means a missing path does not fail the call; leaving `default` out makes the path mandatory, and a missing one fails the call with `extract_refused`. A null at the path counts as missing. A `path` reads JSON, and a text that is not JSON fails the call whatever the `default` |

## A complete workflow

A tour of the language a workflow is written in, with no verb that reaches outside the run.

```yaml runnable
procedures:
  main:
    access: public
    parameters: [ who: { type: String, default: world } ]
    returns: "Dictionary<String, Any>"
    failing: [aborted, concurrent_failed]
    body:
      - let: greeting
        value: { format: "hello, ${who}", with: { who: { ref: who } } }
      - var: branch
        type: String
        value: ""
      - value:
          cases:
            - when: { of: { ref: who }, is: world }
              then: [ { set: branch, value: took-a } ]
            - else: [ { set: branch, value: took-b } ]
      - var: rounds
        type: Int
        value: 0
      - value:
          loop:
            while: { of: { ref: rounds }, is_not: 2 }
            body:
              - set: rounds
                value: { of: { ref: rounds }, plus: 1 }
      - var: walk
        type: "Array<String>"
        value: []
      - let: walked
        value:
          each:
            of: [ one, two ]
            as: item
            index: at
            body:
              - set: walk
                value: { of: { ref: walk }, appending: { format: "${at}:${item}", with: { at: { ref: at }, item: { ref: item } } } }
      - let: parallel
        value:
          call:
            procedure: Standard.Concurrent.allKeyed
            arguments:
              - dictionary:
                  - [left, { closure: { returns: Int, result: 1 } }]
                  - [right, { closure: { returns: Int, result: 2 } }]
      - var: rescued
        type: String
        value: ""
      - let: caught
        value:
          try:
            body:
              - value: { abort: bail out }
            catch:
              - set: rescued
                value: { format: "rescued: ${message}", with: { message: { ref: caught.message } } }
    result:
      dictionary:
        - [greeting, { ref: greeting }]
        - [branch, { ref: branch }]
        - [loop, { ref: rounds }]
        - [walk, { ref: walk }]
        - [parallel, { ref: parallel }]
        - [rescued, { ref: rescued }]
```
