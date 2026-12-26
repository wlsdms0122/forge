# Forge API Reference

`forge` is an LLM-invocation daemon and its client, shipped as one binary. The CLI is the surface for using forge: every consumer (a script, a service, a workflow subprocess) runs the `forge` binary as a subprocess. Nothing else opens the daemon's Unix socket directly.

```
forge serve                       run the daemon (long-running)
forge <subcommand> ...             client subcommands → JSON-RPC over the socket
```

This document covers the full CLI surface and the JSON-RPC methods underneath. For what a workflow file holds and the verbs Forge lends a run, see **[Spec.md](./Spec.md)**.

- [1. Invocation & configuration](#1-invocation--configuration): version, binary/socket discovery, config, env, global options, exit status
- [2. CLI surface](#2-cli-surface): [`serve`](#forge-serve) · [`workflow`](#forge-workflow) · [`schedule`](#forge-schedule) · [`job`](#forge-job) · [`session`](#forge-session) · [`resource`](#forge-resource) · [`service`](#forge-service) · [`status`](#forge-status) · [`policy`](#forge-policy) · [`token issue`](#forge-token-issue)
- [3. RPC transport](#3-rpc-transport)
- [4. RPC methods](#4-rpc-methods)
- [5. Authentication](#5-authentication)
- [6. Policy / ACL](#6-policy--acl)
- [7. Error types](#7-error-types)

---

## 1. Invocation & configuration

### Version

`forge --version` prints the product version, the `[package] version` of `manifest.toml` (e.g. `0.1.0`), and exits. The same version appears in `forge status` under the daemon's identity and in the instance's `runtime.json`, so a client can tell which build a running daemon is.

### Binary discovery

| Source | Used by |
|--------|---------|
| `FORGE_BIN` env | consumers locating the binary; falls back to `forge` on `PATH` |
| `forge` on `PATH` | interactive use |

### Socket discovery

The socket is derived from the instance alone, not from config:

```
socket       = <instanceHome>/forged.sock
instanceHome = <XDG_CONFIG_HOME | ~/.config>/forge/<instance>
instance     = --instance  >  FORGE_INSTANCE  >  "default"
```

`serve` binds that canonical socket. A client without `--instance` honors `FORGE_SOCKET` first, so a spawned child reaches the exact daemon that spawned it without re-deriving the instance. A client never reads config.

An *instance* is one named daemon, with its own socket, config and state. Several daemons running side by side are several instances.

### Config resolution (`serve` only)

The daemon reads one config file, as it starts and at each `forge reload`, and clients never read config. The file is the `--config` path when one is given, and `<instanceHome>/config.toml` otherwise. Each key then resolves in this order:

```
the file read  >  FORGE_* env vars  >  built-in defaults
```

An env var fills only a key the file leaves unset. A number that is not positive where a `[pool]`, `[session]` or `[service.<name>]` key takes one, and a variable that is not the number its key takes, are a `ConfigError`. A `--config` path with no file behind it is a `ConfigError` (`config <path>: no such file`); with no `--config`, `<instanceHome>/config.toml` is read if it is there and the defaults apply if it is not.

### Config file (`config.toml`)

Every key is optional and has a built-in default, so a minimal toml declares only what differs from the defaults and the managed services. A relative path written in the toml resolves against the toml's directory; unspecified directories and logs default under `instanceHome`. The state dir is instance-owned (`<instanceHome>/state`) and not configurable, like the socket.

Every value the file writes is read or refused. A key outside the table below, a value of another type than its key takes, or an empty path, fails `serve` and `forge reload` with a `ConfigError` that names the table, e.g. `config [directory]: unknown key 'root'; known keys: policy, working`. A provider's keys besides `kind` are its settings, string values, and a setting its kind does not read skips the provider as a missing one does. `serve` warns of a skipped table on stderr, and `forge reload` answers with it.

| Table / key | Default | Meaning |
|---|---|---|
| `[directory]` `working` | `<instanceHome>/document` | the working directory: a relative workflow or file path (prompts, scripts) resolves under it, an absolute one is used as written. A relative value resolves against the toml's directory. |
| `[directory]` `policy` | `<instanceHome>/policy` | policy files; a relative value resolves against the toml's directory. |
| `[log]` `jsonl` / `error` | `<instanceHome>/log/forge.log.jsonl` · `…/error.log` | structured + stderr logs |
| `[log]` `maximum_bytes` | `52428800` (50 MiB) | single-file rotation threshold; ≤0 disables rotation |
| `[pool]` `maximum_concurrent_steps` | `10` | concurrent step cap (each `shell` run and each `agent` turn holds a slot); excess queues FIFO |
| `[pool]` `maximum_active_runs` | `256` | concurrent registered-run cap |
| `[session]` `context_limit` | none: the daemon compacts at no size | the conversation size, in tokens, past which a kept session is compacted as an `invoke` takes it up |
| `[session]` `cold_compact_floor` | none: an expired cache compacts nothing | the size past which a kept session is compacted as an `invoke` takes it up once the backend's cache of it has expired |
| `[session]` `retention_days` | `7` | how long a session no `invoke` uses is kept; the daemon drops older ones as it starts and every hour, logging `session.expired`, and a dropped name starts a new conversation |
| `[session]` `compaction_prompt` | the one the binary ships | a file holding the prompt Forge's own compaction asks a conversation for its summary with. Nothing beside the summary tells the next conversation what it is, so the prompt asks the summary to say it; a relative path resolves against the toml's directory, and a file that does not read or holds nothing fails `serve` and `forge reload` with a `ConfigError` |
| `[provider.<name>]` `kind` (+ settings) | one `claude` (claude-cli) | backend instances. `kind` = `claude-cli` \| `codex-cli` \| `openai-compat`. CLI kinds accept `executable` (default: the CLI's name on `PATH`); `openai-compat` requires `endpoint`, the base URL, and an Agent reference without a model leaves the choice to the endpoint. A provider without a known `kind` or a required setting, or with a setting its kind does not read, is skipped. Declaring any drops the built-in claude default, so list it explicitly alongside others. API keys via `FORGE_PROVIDER_<NAME>_API_KEY` env only. |
| `[permission.<name>]` `claude-cli` / `codex-cli` / `openai-compat` | the names `read`, `write` and `full` (see *Permissions*) | what a permission of that name is on a backend of that `kind`, an array of strings in the backend's own words. |
| `[service.<name>]` `command` (+ `working_directory`/`environment`/`auto_spawn`/`log_file`/`restart_backoff_initial_milliseconds`/`restart_backoff_maximum_milliseconds`/`restart_crash_loop_limit`) | no service; for a declared one: `auto_spawn` `true`, `log_file` `<instanceHome>/state/services/<name>.log`, `restart_backoff_initial_milliseconds` `1000`, `restart_backoff_maximum_milliseconds` `30000`, `restart_crash_loop_limit` `5` | a managed child process forge spawns and supervises. `command` is its argv; a relative `command[0]` that contains `/` resolves against the toml's directory. No wait before a restart is longer than the maximum, the first included. A block without `command` is skipped. See CONFIG SCHEMA in `forge serve --help` |
| `[interceptors]` `logging` | `true` | log each agent invocation (request, response, error) to the forge log |

The socket is not a config key; it lives at `<instanceHome>/forged.sock` (see *Socket discovery*). Run `forge status` (or `--json`) to print the daemon's effective config + every key's source: `toml`, `environment (<VAR>)`, `default`, or `instance` for what the instance alone decides (the socket and the state dir). A key the file has changed and the daemon reads only as it starts is printed with the value in force.

### Reloading the config

`forge reload` re-reads the daemon's `config.toml` and puts in force what an `invoke`, the workflow pool and the service supervisor take from it: `[provider.*]`, `[permission.*]`, `[pool]`, `[service.*]`, and of `[session]` `context_limit`, `cold_compact_floor` and `compaction_prompt`. A file `serve` would refuse is refused with the same `ConfigError`, and everything stays as it was. The rest, `[directory]`, `[log]`, `[interceptors]` and `[session] retention_days`, is read as the daemon starts, and the answer names each of those the file has changed as waiting for a restart.

An `invoke` takes the configuration as it opens its session, a named one once its wait for the name is over, and keeps it to its end: its backend, what its permission means, and the sizes and the prompt it is compacted with. A reload changes none of these for an `invoke` that has opened its session, and stops no run and no service that the file still declares.

A `maximum_concurrent_steps` that goes up starts the steps that wait for a slot, in the order they came, as many as there is room for. One that goes down stops no step: those that run keep their slots, and a step that comes waits until fewer slots are held than the cap. `maximum_active_runs` holds the runs registered from then on, and a run registered before it stays.

A service the file no longer declares is stopped, and one it adds is started where `auto_spawn` is on. One whose settings changed runs on as it is and takes them as it next starts. A table that is skipped declares nothing.

An environment variable is the daemon's own, `FORGE_PROVIDER_<NAME>_API_KEY` included, and a reload reads the ones the daemon was started with.

### Permissions

An `invoke` names what its agent is let do under `permission` (see [Spec.md](./Spec.md), `Forge.invoke`). A `[permission.<name>]` table says what the name is on each kind of backend. A key is a provider's `kind`, and its value is in that backend's own words: for a CLI kind the arguments added to its command, and for `openai-compat`, whose commands Forge runs, the patterns of the commands that may run.

```toml
[permission.review]
claude-cli = ["--tools", "Read,Grep,Glob,Bash", "--allowedTools", "Bash(git *)", "--permission-mode", "dontAsk"]
codex-cli = ["-c", 'sandbox_mode="read-only"', "-c", 'approval_policy="never"']
openai-compat = ["git *"]
```

Forge hands a CLI its arguments as they are and does not judge what they allow. A command pattern is an executable and its arguments, matched word by word, and a `*` at its end stands for any arguments after it. `["*"]` is every command, and `[]` is none, which leaves the agent without a tool.

Three names ship with the binary:

| Name | `claude-cli` | `codex-cli` | `openai-compat` |
|---|---|---|---|
| `read` | the tools `Read`, `Glob` and `Grep`, allowed, under `dontAsk` | a read-only sandbox under `approval_policy="never"`, with web search and subagents off | no command |
| `write` | those and `Edit`, `Write` and `NotebookEdit`, under `acceptEdits`, which lets an edit in the working directory through | a `workspace-write` sandbox under `approval_policy="never"` | no command |
| `full` | `bypassPermissions` | `--dangerously-bypass-approvals-and-sandbox` | every command |

A table of a shipped name replaces the kinds it writes and leaves the others. `forge status` prints every name, kind and value as `permission.<name>.<kind>`.

An option Forge writes itself is refused with a `ConfigError` that names the permission, the kind and the option: for `claude-cli` `-p`, `--print`, `--model`, `--input-format`, `--output-format`, `--session-id`, `--resume` and `--settings`, and for `codex-cli` `--model`, `--json`, `--image`, `-i` and a config key under `hooks` or `shell_environment_policy`. Another spelling the CLI takes for one of them is not looked for.

Where an `invoke` on a `codex-cli` backend brings a `tool_start` or a `tool_end` handler, Forge first asks `codex app-server`, with the permission's arguments, whether it would run the hooks. `app-server` takes `-c`, `--enable`, `--disable`, `--sandbox` and `--dangerously-bypass-approvals-and-sandbox`, and refuses options of `codex exec` alone, such as `--profile`, `--ephemeral`, `--ignore-user-config` and `--ignore-rules`. A turn under a permission that holds one of those, or `--cd`, whose folder `app-server` does not follow, fails with `BackendHookUnsupported`. Without a tool handler nothing is asked, and any option of `codex exec` may stand.

An `invoke` takes what its permission means as it opens its session, and keeps it to its end (see *Reloading the config*).

### Environment variables

| Var | Meaning |
|-----|---------|
| `FORGE_BIN` | path to the `forge` binary: set by the daemon for its shell, agent and service subprocesses, with the binary's directory put first on their `PATH`, except that a `PATH` in the `env` of a `shell` or an `invoke` stands as it is written; read by consumers to find the binary |
| `FORGE_INSTANCE` | instance name when `--instance` is omitted; selects the daemon socket |
| `FORGE_SOCKET` | exact socket path; before `FORGE_INSTANCE`, after `--instance`. Injected into spawned subprocesses |
| `FORGE_STATE` | daemon state dir injected into subprocesses for `$FORGE_STATE/scratch/…` artifacts (not socket discovery) |
| `FORGE_ACCESS_TOKEN` | daemon-signed bearer token carried on every RPC: injected into workflow subprocesses at spawn, set by operators for direct use |
| `FORGE_BOOTSTRAP_FD` | read by `serve`: the fd it writes the boot-minted `system:admin` token to before closing it (section 5) |
| `FORGE_PROVIDER_<NAME>_API_KEY` | API key for `[provider.<name>]`, with `<NAME>` the provider's name in upper case |
| `FORGE_WORKING_DIRECTORY` / `FORGE_POLICY_DIRECTORY` | `serve`: `[directory]` `working` / `policy` where the file leaves it unset |
| `FORGE_LOG_JSONL` / `FORGE_ERROR_LOG` / `FORGE_LOG_MAXIMUM_BYTES` | `serve`: `[log]` `jsonl` / `error` / `maximum_bytes` where the file leaves it unset |
| `FORGE_POOL_MAXIMUM_CONCURRENT_STEPS` / `FORGE_POOL_MAXIMUM_ACTIVE_RUNS` | `serve`: `[pool]` `maximum_concurrent_steps` / `maximum_active_runs` where the file leaves it unset |
| `FORGE_SESSION_CONTEXT_LIMIT` / `FORGE_SESSION_COLD_COMPACT_FLOOR` / `FORGE_SESSION_RETENTION_DAYS` | `serve`: `[session]` `context_limit` / `cold_compact_floor` / `retention_days` where the file leaves it unset |
| `FORGE_SESSION_COMPACTION_PROMPT` | `serve`: `[session]` `compaction_prompt` where the file leaves it unset |

### Global options

Every client subcommand accepts these, placed **after** the leaf subcommand (`forge workflow describe bot/review.yaml --instance prod`):

| Option | Meaning |
|--------|---------|
| `--instance <name>` | instance selecting the daemon socket (default `default`) |
| `--token <token>` | bearer token for the call; overrides `FORGE_ACCESS_TOKEN` |

(To reach a daemon at a non-default socket, set `FORGE_SOCKET`; children inherit it.)

Every RPC requires a token (except read-only `daemon.status`), `token.issue` included. It is supplied as input (`--token` or the `FORGE_ACCESS_TOKEN` env var) and never minted on the caller's behalf. The first token is the daemon's boot-minted `system:admin`, handed to its launcher over an inherited fd; from there issuance is delegation (section 5).

### Exit status

| Code | Meaning |
|------|---------|
| 0 | success |
| 1 | the command itself failed: `serve` could not boot (a config it cannot load included), `service register` could not register or lost the daemon, `policy check` denied, `workflow check` found a failing file |
| 4 | the request could not be formed: a missing token, a bad JSON option, conflicting flags, an unusable instance or socket path |
| 5 | the call failed: the daemon returned an RPC error or could not be reached, or `service describe` named a service that is not registered |
| 6 | RPC rejected for a stale or invalid token; reissue it |
| 64 | argument parse error (`EX_USAGE`) |

The exit code reports the call, not the work it started. A `workflow dispatch` whose run fails still exits 0 once the call went through; the failure is in the result (`"status":"failed"` and `error`). A `service send` the service answers with an error is the call's own answer, so it comes back as `ServiceFailed` and exits 5.

---

## 2. CLI surface

Output is human-friendly plain text by default; pass `--json` for machine-parseable output. The "RPC" column links each command to section 4.

### `forge serve`

Run the LLM-invocation daemon over a Unix socket. Long-running; owns LLM backends, workflow execution, schedules, and the ACL gate.

```
forge serve [--instance <name>] [--config <config>]
```

`--instance` picks where to bind (`<instanceHome>/forged.sock`); `--config` only locates the daemon's settings/data. Under `<instanceHome>`: `forged.sock` (RPC socket), `forged.lock` (held by the instance's one daemon while it lives; the file itself stays) and `runtime.json` (self-record: pid, instance, socket, resolved paths; written on boot, deleted on clean shutdown). Refuses to start if a live daemon of the instance already runs. Signals `SIGINT`/`SIGTERM` → graceful shutdown: runs are cancelled first, then the managed services stop. A signal that comes while the daemon boots stops it once it is up.

### `forge workflow`

Dispatch and inspect workflow runs.

Hot reload applies content edits within the workflow schema understood by the running daemon; it is not a schema-migration mechanism. A breaking workflow key change must be deployed as one generation: stop every daemon reading those workflows, install the matching binary and workflows, then restart. Forge intentionally does not retain legacy decoder keys solely to bridge a mixed-generation process.

#### `forge workflow dispatch`

Dispatch a workflow run. RPC: `workflow.dispatch`.

```
forge workflow dispatch [<path>] [--spec <spec>] [--inputs <json>]
                        [--parameters <json>] [--correlator <str>]
                        [--origin <json>]
                        [--root-id <id>] [--parent-id <id>]
                        [--async] [--stream] [--json]
```

| Option | Meaning |
|--------|---------|
| `<path>` | the workflow's path (positional), absolute or under the working directory, e.g. `bot/review.yaml`. Omit when using `--spec` |
| `--spec` | inline workflow JSON, one procedure; use instead of the path argument. The run goes by `<inline>` and is gated by that sigil |
| `--inputs` | workflow inputs, JSON object (default `{}`) |
| `--parameters` | caller passthrough, JSON object; rides the log envelope only |
| `--correlator` | opaque string, ridden through to `service.message` frames |
| `--origin` | `{"kind":"...","id":"..."}`: what dispatched the run |
| `--root-id` / `--parent-id` | parent node-tree context to inherit (tree root id + parent node); normally omitted, since each run self-roots at its own run_id |
| `--async` | return as soon as dispatched (fire-and-forget) |
| `--stream` | stream the run's progress as JSONL (mutually exclusive with `--async`) |

Without `--async`, the command blocks until the workflow completes and returns the full result. The run belongs to that wait: if the command's connection drops before the result, as when it is interrupted, the run is cancelled. With `--async`, it returns immediately with `{run_id, path, status:"running"}`; the run continues in the background, and `forge workflow watch <run-id>` tells how it ends.

With `--stream`, the command keeps the connection open and prints the run's progress as JSONL, one object per line (RPC: `workflow.dispatch_stream`): first the ack (`{id, result:{run_id, path, status:"streaming"}}`), then `{"kind":"workflow.event", ...}` lines, then a terminal `{"kind":"workflow.result","result":{...}}` with the result shape of a blocking dispatch. What the agent of an `agent` step says and the tool calls it makes come as they happen, as `agent.message`, `agent.tool_started` and `agent.tool_ended` events, and so does a text Forge hands it on the way, as `agent.context_added`. Child workflows dispatched by the run share its root and stream too. Disconnecting does not cancel the run (use `workflow cancel`). `--stream` implies JSON output.

Events of runs this stream's root does not await carry `"unawaited": true`. A run is unawaited when the path from the root to it crosses at least one `--async` dispatch edge. The run above that edge does not wait for it, so once the root finishes and the subscription closes, this stream relays no more events from below the edge. A consumer must not wait forever on a `started` it saw for such a run; it learns how such a run ended with `workflow.watch`.

The flag holds in one direction only. Its presence means the terminal event may never arrive on this stream. Its absence does not promise delivery: a cancelled parent, a crash or a dropped connection can still cut a stream short, so a consumer needs a closing rule of its own for those cases.

`unawaited` belongs to the pair of a stream and a run, not to the run: a stream of the async run itself awaits it. An event carries `"async": true` when the edge that started its run did not await that run; the flag is not inherited by the run's children. The relay derives `unawaited` for each stream. It filters no events by lineage: events of unawaited children are relayed like any other, and the consumer decides what to display.

Identity and envelope: the bearer token carries the caller's identity. A workflow subprocess's injected token is a `cli:<path>` token; root / correlator / parameters / origin are then inherited from the parent run server-side and the corresponding flags are ignored (a nested run cannot forge its own coordinates). An operator token (`system:*`) carries no parent, so those flags apply.

#### `forge workflow describe`

Show one workflow's calling contract: description, inputs (type and hint) and the return type. Counterpart to `service describe`. RPC: `workflow.describe`.

```
forge workflow describe <path> [--json]
```

#### `forge workflow active`

Show runs the pool is currently tracking (queued / running / cancelling). RPC: `workflow.list_active`.

```
forge workflow active [--json]
```

#### `forge workflow watch`

Follow the states of runs, whoever started them: a schedule, another session, a service. RPC: `workflow.watch`.

```
forge workflow watch [<run-id>]
```

Prints JSONL, one object per line, the lines of the RPC as they come: first the runs as they stand, then a run each time its state changes. With `<run-id>`, only that run and the runs below it are told of, and the command exits 0 once the run has ended, however it ended, or at once where the first line does not hold it. Without one it goes on until it is interrupted, which stops no run. It exits 5 where the daemon closes the connection.

#### `forge workflow health`

One-shot health check of the workflow pool: slots, waiter ages, run trees, spawn rate, advisory flags. RPC: `workflow.health`.

```
forge workflow health [--json]
```

#### `forge workflow cancel`

Cancel a queued or running workflow. RPC: `workflow.cancel`.

```
forge workflow cancel <run-id> [--json]
```

#### `forge workflow check`

Check workflow YAML file(s) the way the daemon reads them. Local-only; does not contact the daemon. Intended for CI and pre-commit hooks. **No RPC counterpart.**

```
forge workflow check <path>...
```

Reads each file the way the daemon reads one: through the YAML front end using Forge's library, loaded, held to the file convention (a public procedure `main`), and built against the library, the natives and std. What the daemon refuses for a file is what the check prints, so a file passes the check where the daemon admits it. Beside that, no plain string may hold `${` (a string is a literal; `format` interpolates). A line per file: `✓ <path>`; `✗ <path>: cannot read: <error>`; `✗ <path>: refused` followed by the refusal on an indented line (a build refusal starts `build:`); or `✗ <path>: N issue(s)` followed by indented issue lines. When any file fails, `N file(s) failed` is written to stderr and the exit code is 1; otherwise it is 0. Shell globs are expanded by the shell.

### `forge schedule`

Inspect, create, and toggle workflow schedules, both repeating and one-shot.

A schedule fires its workflow on a **trigger**, exactly one of:

| flag | format | meaning |
|------|--------|---------|
| `--every` | duration (`30s 5m 1h 2d`, compound `1h30m`) | repeat forever, every interval |
| `--at` | `HH:mm` (24h) + `--timezone` (IANA), optional `--days mon,wed,fri` | repeat on a wall-clock |
| `--once` | `"yyyy-MM-dd HH:mm:ss"` + `--timezone` | fire once at this wall-clock time |
| `--after` | duration (`30s 5m 1h 2d`, compound `1h30m`) | fire once, this much from now (timezone-agnostic) |

A duration is one or more `<int><unit>` tokens (`s`/`m`/`h`/`d`) summed: `90m` and `1h30m` are both valid; a bare integer is seconds. `--after` is resolved against the daemon clock at creation and stored as an absolute time, so the caller never computes wall-clock time itself and a reload never slides the fire time.

Repeating triggers (`--every`/`--at`) fire until the schedule is deleted. Their first slot counts from the schedule's creation, the modification time of its file, and each later one from the slot before it. Slots that pass while the daemon is down fire once, together, when it is back. Slots that pass while the schedule is disabled do not fire: enabled again, it counts from that moment, and a one-shot whose time has passed stays listed and never fires. One-shot triggers (`--once`/`--after`) fire exactly once, and the daemon removes a spent one once it has fired, unless that fire was denied or its outcome is unknown: such a one-shot stays listed until it is deleted. Fire-state lives in a daemon-owned ledger (`state_directory/fire-ledger.json`), separate from the declaration: recording it *before* dispatch gives at-most-once (no re-fire if the daemon dies mid-fire).

Deleting a schedule removes its trigger, and disabling it holds the trigger back: either way it fires no more, and what it has already fired, running or waiting under `queue`, runs to its end. Stopping a run is `workflow cancel`'s job.

Schedules are daemon state: one file each under `state_directory/schedule/`, written by `create` and removed by `delete`, and a schedule's id is where its file sits there, without the extension. `set_enabled` records in the daemon-owned ledger (`state_directory/schedule-enabled.json`); a schedule is enabled while the ledger holds its id against the workflow it fires, with the moment it was enabled where that was not its creation.

| Command | RPC | Notes |
|---------|-----|-------|
| `forge schedule list [--json]` | `schedule.list` | all schedules (repeating + one-shot) |
| `forge schedule create (--workflow <w> \| --spec <json>) (--every <dur> \| --at <HH:mm> --timezone <tz> [--days …] \| --once <wall-clock> --timezone <tz> \| --after <dur>) [--id --inputs --concurrency]` | `schedule.create` | exactly one trigger flag |
| `forge schedule delete <id> [--json]` | `schedule.delete` | any schedule |
| `forge schedule enable <id> [--json]` | `schedule.set_enabled` | `enabled=true` |
| `forge schedule disable <id> [--json]` | `schedule.set_enabled` | `enabled=false` |

`schedule list` names each schedule file that did not load, and why, on stderr; with `--json` they are the result's `failures`.

### `forge job`

Create and track work tickets (jobs) agents coordinate through. A job is a *work ticket*: durable shared data that carries a task's context across ephemeral agent sessions, distinct from a workflow (the action) and a run (one execution). A ticket is a free-form canvas, not bound to any workflow. Its association with a run is observed: when a run's session runs a ticket-targeting command (`job show` / `job update`), the daemon records the attachment. `status` is a free string forge never interprets; its vocabulary belongs to the agents. Every mutation is stamped with the id of the caller's token (each token has its own id), not with its principal.

| Command | RPC | Notes |
|---------|-----|-------|
| `forge job create --title <t> [--brief --refs --origin --plan --parent-job --status --id] [--json]` | `job.create` | `--refs`/`--plan` take JSON arrays; `--origin` an opaque JSON object |
| `forge job show <id> [--json]` | `job.show` | full ticket: brief, refs, plan, comments, events, children |
| `forge job list [--status <s>] [--origin-key <k> --origin-value <v>] [--json]` | `job.list` | summary rows, newest-updated first |
| `forge job update <id> [--note --brief --ref --ref-note --item --item-desc --item-status --status] [--json]` | `job.update` | field-level ops, append-safe |
| `forge job delete <id> [--json]` | `job.delete` | remove a reviewed ticket (unlinks it from its parent) |

### `forge session`

List, show and delete the agent sessions kept by name. An `invoke` that names a `session` speaks through a conversation that outlives it (see [Spec.md](./Spec.md), `Forge.invoke`). The daemon keeps one record per name under `<instanceHome>/state/sessions/<name>.json`: the backend's handle on the conversation, the settings the session was made with, and when it was made and last used. The conversation itself stays with the backend. A record is written when a turn finishes, so a session no turn finished in is not kept.

| Command | RPC | Notes |
|---------|-----|-------|
| `forge session list [--json]` | `session.list` | every kept session, by name |
| `forge session show <name> [--json]` | `session.show` | one session: its settings, the backend's handle and its line |
| `forge session delete <name> [--json]` | `session.delete` | drop the record; the name starts a new conversation next time |
| `forge session hold <name> [-- <command...>]` | `session.hold` | hold the session while the command runs, or until interrupted; invokes that name it wait behind |

### `forge resource`

Inspect files under the working directory. The daemon hands out only relative paths with no hidden part and no link leading out of the directory, and external tools (admin, scripts, agents) read files through these RPCs instead of touching the filesystem.

#### `forge resource list`

List files under the working directory. RPC: `resource.list`.

```
forge resource list [--json]
```

Plain output: tab-separated `<path>\t<size>\t<mtime-iso>`.
JSON: `{ "resources": [ { "path": "...", "size": N, "mtime": "..." } ] }`.

#### `forge resource read`

Read a single resource file. RPC: `resource.read`.

```
forge resource read <path> [--max-bytes N] [--json]
```

| Option | Meaning |
|--------|---------|
| `<path>` | Path relative to the working directory. An absolute path, a `..` part, a hidden part and a link leading out are rejected by the daemon |
| `--max-bytes` | Truncation cap, a positive number, default 64 KiB. The body holds the whole characters that fit in it. Where the file holds more, standard error says so and, with `--json`, `truncated` is true |

Plain output: body. JSON: `{ "path", "body", "size", "truncated" }`.

### `forge service`

Inspect, register, and call external services, and control the managed child processes the daemon supervises. An external service (e.g. `slack`) is a process that registers with the daemon and implements a capability forge itself does not.

#### `forge service list`

List registered services. RPC: `service.list`.

```
forge service list [--json]
```

#### `forge service describe`

Show one service's call schema: its description and the actions/ops it accepts, with params and returns. The contract to consult before `forge service send`. RPC: `service.list` (filtered to one).

```
forge service describe <name> [--json]
```

#### `forge service register`

Run the current process as a service, a long-lived **co-process**. forge owns the socket and the `service.register` handshake; the parent process speaks JSON over stdio and never touches the socket. RPC: `service.register` + `service.ack`.

```
forge service register <name> [--schema <json>]
```

| Option | Meaning |
|--------|---------|
| `<name>` | service name to register (e.g. `slack`) |
| `--schema` | call schema, JSON object (advertised via `forge service list`) |

The bearer token (`FORGE_ACCESS_TOKEN` / `--token`) is read once at startup. The daemon binds the service name to the token's principal: a `service:<name>` token may only register/ack as that service (a mismatching `<name>` fails loud), a `cli:*` workflow subprocess is rejected outright, and operator principals (`system:*`, `admin:*`) may register any name.

| Stream | Content |
|--------|---------|
| stdout | one JSON line per incoming frame: a `service.message`, or a `service.message_cancelled` for one that came before. A frame of a `kind` the service does not know is to be passed over |
| stdin | one JSON line per ack: `{"message_id":"...","result":{...}}` or `{"message_id":"...","error":{...}}` |
| stderr | the registration, each ack line dropped or refused, and what it exits for |

It connects and registers once. Any failure (connect refused, register rejected, connection lost) exits **1**; the parent treats that as fatal and exits, and the supervisor respawns the whole service with a fresh token. The last to register a name has it, and the one that had it loses its connection. Exits 0 on stdin EOF.

#### `forge service send`

Hand a JSON payload to a registered service. RPC: `service.send`. To run a workflow use `forge workflow dispatch`: `send` is for external services only.

```
forge service send <name> --payload <json> [--async] [--json]
```

`--async` returns as soon as the work is dispatched (`{message_id, status:"dispatched"}`) instead of blocking for the service's result.

#### Managed-service control

Control the child processes forge itself spawns/supervises (`[service.<name>]` entries in `config.toml`). `run`, `shutdown` and `restart` are the operator surface: a `cli:*` workflow-subprocess token is rejected, and a `service:<name>` token may only act on its own name. `status` takes any token. `forge reload` applies a change of the entries.

| Command | RPC | Notes |
|---------|-----|-------|
| `forge service run <name> [--json]` | `service.run` | start a managed service |
| `forge service shutdown <name> [--json]` | `service.shutdown` | stop a managed service |
| `forge service restart <name> [--json]` | `service.restart` | stop and start |
| `forge service status [--json]` | `service.status` | supervision state of every managed service |

### `forge status`

Print the daemon's identity (instance, version, socket, pid, uptime), its effective `ForgeConfig` with each value's source (section 1), and runtime counts (schedules, jobs, services). RPC: `daemon.status` (token-free). If the socket is dead, falls back to reading `runtime.json` for a "not running / crashed" diagnostic.

```
forge status [--json]
```

### `forge reload`

Re-read the daemon's `config.toml` and put in force what a running daemon can take (see *Reloading the config*). RPC: `daemon.reload`.

```
forge reload [--json]
```

Prints the keys now in force with a new value, those that wait for a restart, the tables the daemon skipped and why, and the services added, removed and changed; `nothing changed` where there is none of these. A key is spelled as `forge status` prints it.

### `forge policy`

Inspect the ACL policy that gates `workflow dispatch`.

| Command | RPC |
|---------|-----|
| `forge policy list [--json]` | `policy.list` |
| `forge policy check <principal> <workflow> [--json]` | `policy.check` |

`policy check` exits 1 (in addition to printing) when the call is denied. `policy list` names each policy file that did not load, and why, on stderr; with `--json` they are the result's `failures`.

### `forge token issue`

Mint a daemon-signed bearer token. RPC: `token.issue`. Like every RPC it requires a presented token, and mints under attenuation: only an admin-tier presenter (`system:admin` / `admin:<user>`) may delegate (section 5).

```
forge token issue <principal> [--json]
```

`<principal>` is required: `system:runner`, `system:admin`, or `admin:<user>`. The issuer states the identity explicitly. See section 5 for the issue gate. The very first token comes from the daemon's boot fd, not this call.

### `forge hook`

Internal. What the daemon has an agent backend run as its hook around a tool, where an `invoke` brings a `tool_start` or a `tool_end` handler. RPC: `hook.call`.

```
forge hook <name>
```

`<name>` is the daemon's, given for one agent process and gone with it. The hook's input is read from stdin as the backend writes it and handed to the daemon, which runs the handlers. The command writes the output the daemon answers with, to stdout where the exit is 0 and to stderr otherwise, and exits as the daemon answers. Where it could not ask (no token, no daemon, a name no process waits under, an input that is not JSON) it exits 2, the code a backend blocks the tool on.

---

## 3. RPC transport

Clients speak **line-delimited JSON-RPC over a Unix domain socket** (`<instanceHome>/forged.sock`). One JSON object per line, `\n`-terminated.

Request:

```json
{"id": "<client-id>", "method": "<method>", "params": { ... }}
```

Response on success:

```json
{"id": "<client-id>", "result": { ... }}
```

Response on error:

```json
{"id": "<client-id>", "error": {"type": "<ErrorType>", "message": "<text>"}}
```

A line that is no request (not a JSON object, or without a string `id` or `method`) is answered with a `ProtocolError` under the `id` it carries, or `"id": null` where it carries none that reads.

**Streaming methods** (`service.register`, `workflow.dispatch_stream`, `workflow.watch`, `session.hold`) keep the connection open and emit multiple lines: first an ack envelope, then a stream of frames.

The CLI flattens this: a `--json` command prints the `result` object; an RPC error becomes a non-zero exit (code 5, or 6 for `TokenRejected`) with the message on stderr.

---

## 4. RPC methods

Auth column: `token` means a valid bearer token is required in `params.token`; `operator` means a valid token whose principal is not `cli:*` (a `cli:*` token is refused with `ProtocolError`); `none` means unauthenticated (read-only). All methods require a token except `daemon.status` (read-only introspection and liveness). `token.issue` mints under attenuation from the presenter's principal (section 5).

| Method | Auth | Streaming | CLI |
|--------|------|-----------|-----|
| `workflow.dispatch` | token | no | `workflow dispatch` |
| `workflow.dispatch_stream` | token | **yes** | `workflow dispatch --stream` |
| `workflow.describe` | token | no | `workflow describe` |
| `workflow.list_active` | token | no | `workflow active` |
| `workflow.watch` | token | **yes** | `workflow watch` |
| `workflow.health` | token | no | `workflow health` |
| `workflow.cancel` | token | no | `workflow cancel` |
| `schedule.list` | token | no | `schedule list` |
| `schedule.set_enabled` | token | no | `schedule enable`/`disable` |
| `schedule.create` | token | no | `schedule create` |
| `schedule.delete` | token | no | `schedule delete` |
| `job.create` | token | no | `job create` |
| `job.show` | token | no | `job show` |
| `job.list` | token | no | `job list` |
| `job.update` | token | no | `job update` |
| `job.delete` | token | no | `job delete` |
| `session.list` | token | no | `session list` |
| `session.show` | token | no | `session show` |
| `session.delete` | token | no | `session delete` |
| `session.hold` | token | **yes** | `session hold` |
| `resource.list` | token | no | `resource list` |
| `resource.read` | token | no | `resource read` |
| `policy.list` | token | no | `policy list` |
| `policy.check` | token | no | `policy check` |
| `token.issue` | token | no | `token issue` |
| `hook.call` | token | no | `hook` |
| `daemon.status` | none | no | `status` |
| `daemon.reload` | operator | no | `reload` |
| `service.send` | token | no | `service send` |
| `service.list` | token | no | `service list` / `service describe` |
| `service.register` | operator | **yes** | `service register` |
| `service.ack` | operator | no | (internal to `service register`) |
| `service.run` | operator | no | `service run` |
| `service.shutdown` | operator | no | `service shutdown` |
| `service.restart` | operator | no | `service restart` |
| `service.status` | token | no | `service status` |

### `workflow.dispatch`

Single entry point for all workflow dispatch. Operator/runner/admin fresh-root calls and nested calls from inside a workflow are distinguished by the **token**.

**params**

| Field | Req | Notes |
|-------|-----|-------|
| `token` | ✅ | identity derived from claims; caller cannot set `principal` |
| `path` | △ | the workflow's path, absolute or under the working directory, exclusive with `spec` |
| `spec` | △ | inline workflow JSON, one procedure, read using `Forge`; the run goes by `<inline>` in place of a path |
| `inputs` | no | object, default `{}` |
| `async` | no | bool, default `false` |
| `parameters` / `correlator` / `origin` / `root` | no | honored only for fresh-root tokens; for a workflow-subprocess token they are inherited from the parent `WorkRecord` and caller values are ignored |

`root`: `{"root_id": "...", "parent_id": "..."}`, the parent node tree to attach under. Omit to self-root (the run's node tree roots at its own run_id, so `root_id == run_id`). `origin`: `{"kind": "...", "id": "..."}`, what dispatched this run. The kind is the caller's `origin` where it gives one, and `rpc` where it gives none; a schedule fire has kind `schedule` and the schedule id, and a run another run started, by a `dispatch` step or from its subprocess, has kind `workflow` and the parent run id. Read inside the workflow through the `origin` verb, `{ call: { procedure: origin } }`, whose `kind` and `id` are these.

**result** for `async=false`:

```json
{"run_id":"...","path":"...","status":"ok","duration_ms":1234,"output":<value>}
{"run_id":"...","path":"...","status":"failed","duration_ms":1234,"error":{"type":"...","message":"..."}}
```

`output` is the value the workflow returned, as itself: a struct as an object of its fields, a value of an enum as the name of its case, or as `{"<case>": {…}}` with the fields the case carries, a dictionary as an object of its entries with each key spelled as text, an array as an array, a string, a number or a bool as itself, and null as null. Bytes are an array of their numbers. A value JSON cannot hold, a procedure or a dictionary two of whose keys are spelled as one text, fails the run with `UnwritableValue`. A run that failed returned nothing and has no `output`: its `status` and `error` say why. A `workflow.completed` event carries the same value in its `output` field.

**result** for `async=true`:

```json
{"run_id":"...","path":"...","status":"running"}
```

`running` acknowledges acceptance, not completion. The policy gate and the run cap are evaluated before the call returns: a denied principal, or a run past the cap, gets the error synchronously, never a `running`, and a `workflow.cancel` of the `run_id` finds the run. An accepted run starts, and what fails it after that is the run's own failure, a `workflow.failed` event in the forge log.

### `workflow.dispatch_stream`

Streaming variant of `workflow.dispatch`, with the same params (minus `async`) and the same identity/envelope/policy rules. The connection stays open for the run's lifetime and relays its progress:

```json
{"id":"<client-id>","result":{"run_id":"...","path":"...","status":"streaming"}}
{"kind":"workflow.event","event":"workflow.started","run_id":"...","workflow_name":"...","inputs":{...},"input_preview":"...","input_len":...,"root_id":"...","ts":..., ...}
{"kind":"workflow.event","event":"step.started","step":"...","action":"Forge.shell|Forge.agent|...","node_id":"...","parent_node_id":"...", ...}
{"kind":"workflow.event","event":"agent.message","step":"...","node_id":"...","text":"...","text_preview":"...","text_len":..., ...}
{"kind":"workflow.event","event":"agent.tool_started","step":"...","node_id":"...","tool":{"id":"...","name":"...","input":<value>,"command"?:"...","subagent":bool}, ...}
{"kind":"workflow.event","event":"agent.tool_ended","step":"...","node_id":"...","tool":{"id":"...","name":"..."},"status":"succeeded|failed|denied","output":"...","output_preview":"...","output_len":..., ...}
{"kind":"workflow.event","event":"agent.context_added","step":"...","node_id":"...","tool":{"id":"...","name":"..."},"text":"...","text_preview":"...","text_len":..., ...}
{"kind":"workflow.event","event":"step.completed","step":"...","output":<value>,"output_preview":"...","output_len":..., ...}
{"kind":"workflow.event","event":"workflow.completed","output":<value>,"output_preview":"...","output_len":...,"duration_ms":..., ...}
{"kind":"workflow.result","result":{...same shape as blocking dispatch result...}}
```

An event's `workflow_name`, like a run record's, is the workflow's path, or `<inline>`. Event lines are `WorkflowEvent` objects (`workflow.started/completed/failed`, `step.started/completed/failed`, `agent.message`, `agent.tool_started/tool_ended`, `agent.context_added`) filtered to this run's **root**. A step is a call of a verb that reaches outside the program, from its native's start to its return or throw, named by the statement that called the verb, and its `action` is the verb's full name, or the native's (`Forge.Native.<verb>`) where a workflow calls one directly. A `step.completed` event's `output` is the value the verb returned, in the JSON form a run's `output` takes, and is left out where JSON cannot hold it. `step.completed` and `workflow.completed` carry `output_preview` and `output_len` beside `output`, and `workflow.started` carries `input_preview` and `input_len` beside `inputs`: the preview is the value's JSON text, or a string's own text, cut to its first 2000 characters, and the length counts the characters of the whole text. A null previews as `null`. Where a value is left out, its preview and length are left out with it, so a `step.completed` without `output_preview` is a step whose value JSON cannot hold. The forge log writes the previews and leaves out `output`, `inputs` and a message's `text`. A `step.failed` event's `error_message` is the trace of the call, a colon, and the failure's sentence, whatever the failure and whether or not a catch takes it, and a refusal that carries a trace of its own keeps that deeper trace, so the rounds of a loop and the pieces of a fan-out, which share one `step`, differ there. Each call of a step is a node of its own: its `step.started` and its `step.completed` or `step.failed` carry one `node_id`, and its `parent_node_id` is the node it ran in, the run's or that of the step whose call ran it (an `invoke` running its body, an `agent` call running a handler). Child workflows dispatched by the run (a `dispatch` step) inherit the root and stream too, under the node of that step; `root_id`/`node_id`/`parent_node_id` let the consumer rebuild the tree. A policy denial is returned as a plain RPC error line (no stream). The run the ack names is in the pool by then, as one an `async` dispatch answers with is, unless it was refused. Where it was (e.g. run cap), the terminal `workflow.result` line carries the real error type in `error.type`, by the same mapping the blocking path's RPC error envelope uses. If the client disconnects mid-run the run continues (same semantics as `async=true`); interruption is `workflow.cancel`'s job.

The `agent.*` events tell of an `agent` step's turn while it runs. They carry the `step` and the `node_id` of the step that sent the turn, so the turns a handler sends stand under the handler's own steps and a child run's under the child's. They come after that step's `step.started` and before its `step.completed` or `step.failed`, in the order the backend tells of them, and a turn that fails has told what came before it failed. The daemon relays every one and says only whose it is: what to display is the consumer's to decide. A compaction is no turn of a step, so neither the summary nor the tool calls of one are told. None is kept: a stream carries what happens while it is open, and what a dropped connection missed is not sent again.

- `agent.message`: one text the agent of the turn wrote, sent once the backend tells it whole. It is never a fragment of a text, a subagent's or empty. `text_preview` and `text_len` are to `text` what `output_preview` and `output_len` are to `output`. The turn's answer, unless it is empty, is the last of them, and the step's `output` is its text. An answer the backend gives as the turn's result alone is sent as a message too.
- `agent.tool_started` and `agent.tool_ended`: the start and the end of one tool call of the turn. The calls are the ones a `turn_end` handler finds in the turn's `tools` (see [Spec.md](./Spec.md), `Forge.events`), under the same `id`. At the start `tool` has the fields of a `Forge.ToolUse`, with `command` left out where the call runs no command line, and at the end the `id` and the `name` that tell which call is over. `status` is the case of a `Forge.ToolStatus`, and `output` is what the tool returned, or why it did not, uncut. A call whose end the backend never tells, such as one still running as the turn fails, has no `agent.tool_ended`. The forge log has a turn's calls as `agent.tool` and does not write these two.
- `agent.context_added`: Forge handed the agent a text a `tool_end` handler returned (see [Spec.md](./Spec.md), `Forge.events`). `tool` has the `id` and the `name` of the call it was returned at, and `text`, `text_preview` and `text_len` are as in `agent.message`. It comes as the text is handed over, which is before that call's `agent.tool_ended` on one backend and after it on another. The agent reads the text with its next request, so what the turn does after that request it does with the text in the conversation. A text the agent was not handed has no event.

On `codex` the calls are told by its hooks where the `invoke` brings a tool handler and by its stream where it brings none, and the two name a call by different `id`s and may spell its `input` differently. Under a tool handler, a call `codex` runs no hook at the end of has its `agent.tool_ended` as the process ends, after what the turn did in between. A web search of `codex` starts before its query is told, so its `input` at the start may lack it.

### `workflow.describe`

**params** `{"token","path"}`. **result**

```json
{"path","description"?,
 "inputs":{"<key>":{"type","hint"?}},
 "returns"}
```

`inputs` is `main`'s parameters. `type` is the declared type as the language spells it (`String`, `Array<String>`, `String?`, …); an input of an Optional type is one a caller may leave out, and the daemon hands it null. An input the file gives a `default:` reads Optional too, and the workflow settles the null it is handed to that default. `hint` is what the file writes under the input's `hint:`. `returns` is the declared return type. Empty `inputs` is returned as `{}` (not omitted) so the caller can iterate without null-checks. Unknown workflow → WorkflowNotFound `workflow not found: <path>`.

### `workflow.list_active`

**params** `{"token"}`. **result**

```json
{"runs":[{"run_id","workflow_name","origin","principal","state",
          "root_id","parent_run_id"?,"async",
          "enqueued_at","started_at"?,"held_slots"}],
 "maximum_concurrent_steps":N,"free_slots":N,"queued_waiters":N}
```

`state` ∈ `queued|running|cancelling`. A run is `queued` until its body starts and `running` from then on, also while a step of it waits for a slot, which `queued_waiters` counts. `maximum_concurrent_steps` is the cap in force, and `free_slots` is 0 while the steps that run hold as many slots or more, as after a reload that lowered it. `principal` is who started the run; the run itself acts as `cli:<workflow_name>`. Times are epoch seconds. `started_at` is omitted until the run's body starts. `root_id` is the root the run shares with the runs of its tree, `parent_run_id` the run that started it, omitted where none did, and `async` whether it was started without being awaited.

### `workflow.watch` (streaming)

Follow the states of runs, whoever started them.

**params** `{"token","run_id"?}`. With `run_id`, the run and every run below it. Without it, every run the caller may see.

```json
{"id":"<client-id>","result":{"runs":[{...run...}]}}
{"kind":"workflow.run","run":{...run...}}
```

The ack carries the runs as they stand: the active ones and the last 1,024 that ended. A `workflow.run` line, with the whole row, follows when a run's state changes, and when the body of one cancelled while queued starts. A watcher that reads slowly is told the latest state of a run, not each one it passed through, and slows no run.

A row is `{"run_id","workflow_name","state","origin","principal","root_id","parent_run_id"?,"async","enqueued_at","started_at"?,"ended_at"?,"duration_ms"?,"status"?,"error"?}`, its fields those of `workflow.list_active`. `state` ∈ `queued|running|cancelling|ended`. An ended run has an `ended_at`, a `duration_ms` and a `status`, `ok` or `failed`, and a failed one an `error` of `type` and `message`, the message cut to its first 300 characters. The value a run returned is not in its row.

A run that is not among the rows of an ack is over, and the daemon no longer knows how it ended: it ended long ago, or before this daemon started, or it was refused as it was admitted. The daemon tells of a run once it is among these rows, so one just started is never missing. A `run_id` the daemon does not know is answered with no rows. Where the daemon forgets an end a watcher has not read, it closes that watcher's connection, and the ack of the next watch answers.

With `run_id`, nothing follows the `ended` row of that run, or an ack without it. Runs below it that it did not await may still be running. Without `run_id` the stream lasts until the connection closes. Closing it stops no run.

A run's token sees its own run and the runs below it, and naming another run the daemon knows is refused with `ProtocolError`. A run started below it once the daemon has forgotten the token's own run is not among them. Any other token sees every run. What the limit keeps from a run's token is the runs that ended and why they failed, and how much a watch sends it: the active runs are open to every token, in `workflow.list_active` and `workflow.health`.

### `workflow.health`

One-shot pool health snapshot with advisory flags.

**params** `{"token"}`. **result**

```json
{"slots":{"max":N,"free":N,"waiters":[{"run_id","waited_ms"}]},
 "runs":{"active":N,"cap":N,"refused_total":N,
         "oldest":[{"run_id","workflow_name","state","age_ms"}],
         "trees":[{"root_id","runs":N,"names":{"<path>":N}}]},
 "dispatch":{"last_60s":N},
 "flags":[{"kind":"...","class":"saturation|anomaly", ...}]}
```

`max` and `cap` are the `[pool]` caps in force, and `free` is 0 while the steps that run hold `max` slots or more. `flags` are threshold-derived advisories: `long_wait` (a waiter queued ≥60s), `long_run` (a run alive ≥30min), `big_tree` (≥16 runs under one root), `high_rate` (≥30 dispatches in 60s), `runs_refused` (any refusal in 60s). Each flag carries the fields of the row that tripped it. `oldest` and `trees` list the first five, and the flags cover every run and tree.

### `workflow.cancel`

**params** `{"token","run_id"}`. **result** `{"cancelled":bool,"run_id"}`. `cancelled=false` means the id was already unregistered (finished/failed). Cancelling a live run is gated by policy on that run's workflow path, the same dispatch ACL, so a principal that may not dispatch a workflow may not cancel its runs either.

### `schedule.list`

**params** `{"token"}`. **result**

```json
{"schedules":[{"id","workflow","trigger","concurrency","enabled",
               "inputs","source","next_fire_at"?,
               "last_attempt_at"?,"last_outcome"?,"outcome_at"?,"reason"?,"spent"?}],
 "failures":[...],"flags":[{"kind":"schedule_denied","schedule_id","reason"?,"outcome_at"?}]}
```

`trigger` is the trigger dict, one of `{"every":"1h"}`, `{"at":"09:20","days":["mon",…]?,"timezone":"Asia/Seoul"}`, or `{"once":"2026-06-20 09:00:00","timezone":"Asia/Seoul"}`. All schedules appear (repeating and one-shot). `next_fire_at` is a UTC ISO8601 display estimate (absent for a one-shot that is spent, or whose time passed while it was disabled). `last_attempt_at` is the last consumed fire slot, from the ledger. It is an attempt, recorded before dispatch for at-most-once, so it advances even when the fire could not launch. `last_outcome` is that slot's disposition: `launched` (the scheduler committed the slot to the run chain; the run's start is the `schedule.fired` log event with its run_id, written once the run is admitted, and its success or failure is in the run's own record), `denied` (the fire could not start a run, with a machine-readable `reason`: `workflow_missing`, `workflow_invalid` or `spec_decode` when its target could not be resolved, `policy_denied` when the policy refuses its principal, and for a one-shot `run_cap_exceeded` or `daemon_shutting_down` when its run was refused as it was admitted), or `skipped` (the concurrency policy dropped it, a normal disposition and not a failure). A repeating fire is `launched` before its run is admitted, since it may wait behind an earlier run; one refused then, at the run cap or during shutdown, stays `launched` and logs `schedule.denied` with `stage: dispatch` and the run_id in place of `schedule.fired`. `last_outcome: "unknown"` means the disposition cannot be known (a ledger entry from before an upgrade, or a crash between attempt and close); it is reported as a value so it stays distinct from a clean close. The field is absent only while an attempt is in flight. `last_attempt_at` is the wall-clock moment of the attempt (the phase anchor slot is internal, and after downtime catch-up the two differ). `spent` (one-shot only) is true when its slot was consumed and it will not fire again. An attempt consumes the slot even if it was denied, and a one-shot whose outcome is `denied` or `unknown` is not removed: it stays listed, a denied one with its flag, until it is deleted. `flags` follows the `workflow.health` advisory conventions: `schedule_denied` marks a schedule while its latest slot's outcome is `denied`. `failures` lists the schedule files left out, each with its refusal, a part of a directory the scan could not see among them at path `<scan>`.

### `schedule.set_enabled`

**params** `{"token","id","enabled":bool}`. **result** `{"id","enabled"}`. Gated by the dispatch ACL on the schedule's target workflow.

### `schedule.create`

Creates a schedule in `state_directory/schedule` (daemon-owned). Fails if the `id` collides, no workflow loads at the `workflow` path, the inline `spec` fails decode/validation, or the caller's principal is not allowed to dispatch the target workflow (`policy/*.yaml`, checked against its path, or `<inline>` for a spec). The caller's principal is not stored. Each fire runs as `system:schedule:<id>` and is checked against the policy again, so the policy must grant that principal the target (for example through `system:*` or `system:schedule:*`). A fire the policy refuses starts no run, closes its slot as `denied` with reason `policy_denied`, and is logged as a `schedule.denied` event with `stage: resolve`.

Fire target via `workflow` (a path) or `spec` (inline), the same rules as `workflow.dispatch`: mutually exclusive, and `spec` runs under the `<inline>` sigil. A schedule file writes one of the two; a file writing both is a load failure. At create time the spec is read the way a workflow file is, through the YAML front end using Forge's library, and loaded, so what the front end or the load refuses surfaces at create time. It is built there too, so a refusal of the build surfaces at create time as well. The spec is stored on the schedule record as written and read again on every fire.

**params**

| Field | Req | Notes |
|-------|-----|-------|
| `token` | ✅ | any authenticated token |
| `workflow` | △ | the workflow's path, absolute or under the working directory, exclusive with `spec` |
| `spec` | △ | inline workflow JSON, one procedure, read using `Forge`; runs as `<inline>` |
| `every` | △ | interval duration (`"30s" "5m" "1h" "2d"`), repeating |
| `at` | △ | wall-clock `"HH:mm"` (24h), repeating; requires `timezone` |
| `once` | △ | wall-clock `"yyyy-MM-dd HH:mm:ss"`, one-shot; requires `timezone` |
| `after` | △ | relative duration, one-shot; resolved at creation, stored as absolute |
| `timezone` | △ | IANA id (`"Asia/Seoul"`), required with `at`/`once`; refused with `every`/`after` (`after` displays in UTC) |
| `days` | no | weekday filter for `at` (`["mon",…]`, any case); omit for every day; refused with `every`/`once`/`after` |
| `id` | no | string; auto-generated (`s-<ts>-<rand>`) if omitted |
| `concurrency` | no | `queue` \| `skip` \| `replace`, default `queue` |
| `inputs` | no | object passed to the workflow on fire |

Exactly one of `every` / `at` / `once` / `after`. **result** `{"id","workflow","trigger","fire_at"?}` (`fire_at` present for one-shot; `workflow` is the sigil `<inline>` when created with `spec`).

### `schedule.delete`

Deletes a schedule by id. Gated by the dispatch ACL on the schedule's target workflow. It fires no more, and what it has fired, running or queued, runs to its end.

**params** `{"token","id"}`. **result** `{"id","deleted":true}`.

### `job.create`

Create a work ticket.

**params**

| Field | Req | Notes |
|-------|-----|-------|
| `token` | ✅ | any authenticated token |
| `title` | ✅ | human-readable title |
| `brief` | no | self-contained brief (default `""`) |
| `refs` | no | array of `{"ref","note"?}` objects or plain strings |
| `origin` | no | opaque JSON object (forge-agnostic; e.g. slack `{channel, thread_ts}`) |
| `plan` | no | array of `{"id"?:int,"desc","status"?}` objects or plain strings; omit `id` to auto-number |
| `parent_job` | no | parent ticket id; must exist, and the child is linked into its `children` |
| `status` | no | free string; a ticket created without one has none. forge sets no status of its own, on the ticket or on a plan item |
| `id` | no | string; auto-generated (`j-<rand>`) if omitted |

**result** `{"job_id","id","title","status"?}`.

### `job.show`

**params** `{"token","id"}`. **result** `{"job":{...}}`: the full ticket (title, status, brief, refs, plan, comments, events, children, created/updated stamps) plus derived `open` (an opening event with no terminal yet, other than the calling run's own, in `job.list` too) and, when the ticket has children, `children_detail` (`[{"id","title","status"?}]`, or `{"id","missing":true}` for a dangling link). When called by a live run's token, the daemon records the attachment as a touch event. Unknown id → ProtocolError `job not found: <id>`.

### `job.list`

**params** `{"token","status"?,"origin_key"?,"origin_value"?}`; `status` filters on the exact status string; `origin_key`+`origin_value` filter on an origin-object entry. **result**

```json
{"jobs":[{"id","title","status"?,"updated_at","open",
          "last_event"?,"parent_job"?,"children"?,"origin"?}],
 "failures":[{"path","reason","mtime"}]}
```

Sorted by `updated_at`, newest first.

A job file that does not load is left out of `jobs`, told of in `failures`, and named once on the daemon's stderr, at the reload that first meets it.

### `job.update`

Field-level edits: each present param applies independently (append-safe; several runs may update one ticket concurrently).

**params** `{"token","id"}` plus any of: `note` (append a comment), `brief` (set/replace), `ref` + `ref_note`? (append a reference pointer), `item` (int plan-item id) + `item_status`? + `item_desc`? (an existing item keeps what is not given, and a new one needs its `item_desc`), `status` (set the overall status). When called by a live run's token, the daemon records the attachment as a touch event.

**result** `{"id","status"?}`.

### `job.delete`

**params** `{"token","id"}`. **result** `{"id","deleted":true}`. Removes the ticket, unlinks it from its parent's children and clears its own children's `parent_job`. The tickets it edits so are stamped with the caller.

### `session.list`

**params** `{"token"}`. **result**

```json
{"sessions":[{"name","provider","handle","model"?,"permission","created_at","used_at","turns","context_tokens"?,"compact","compact_mode","compactions",
              "needs_session_start","needs_context_start","holder"?,"waiting"}]}
```

Sorted by name; a name is in lowercase, whatever case the `invoke` spelled it in. `handle` is what the backend wrote to find the conversation again (`claude`: `{"session_id","turn_index","established"}`). What was said in a session is not in its row: an OpenAI-compatible backend's `handle` comes without the messages the record holds, and a summary of Forge's compaction that waits for its turn is left out. `model` and `permission` are the session's settings as its first `invoke` gave them; where it gave none, `model` is absent and `permission` is null. `turns` counts the turns finished since the conversation started. `context_tokens` is the conversation's size as the last turn the daemon ran ended, which is what the next turn reads (what that turn's last request read in, cached or not, and what it answered), absent until a turn reports one and again after a compaction until the next turn measures it. `compact` is when the daemon compacts the session as an `invoke` takes it up (`"auto"`, `"none"` or a size in tokens), `compact_mode` whose compaction shrinks it (`"auto"`, `"provider"` or `"builtin"`), and `compactions` how many times the conversation was compacted, by the daemon or by a turn. `needs_session_start` is whether the session started and no `invoke`'s `session_start` handler has run since, and `needs_context_start` whether the conversation holds no context an `context_start` handler built: the session started or was compacted since one ran. `holder` is who holds the session now, absent while no one does (`{"kind":"invoke","run_id"?}` for an `invoke`, `{"kind":"hold","pid","command"}` for a `session.hold`), and `waiting` how many wait behind it.

A record that does not read is left out of the list; `session.show` says why. One whose file reads and holds no record of this version, a record without `permission` among them, is replaced once a turn finishes in the new conversation its name starts (see [Spec.md](./Spec.md), `Forge.invoke`).

### `session.show`

**params** `{"token","name"}`. **result** `{"session":{...}}`, one row of `session.list`. Unknown name, a name that is not a session name, or a record that does not read → `SessionStoreError`.

### `session.delete`

**params** `{"token","name"}`. **result** `{"name","deleted":true}`. Removes the daemon's record and leaves the backend's conversation alone. A held session, or a name with no record → `SessionStoreError`.

### `session.hold`

**params** `{"token","name","pid","command"}`. Holds the session for a process outside the daemon: it waits in the session's line like an `invoke`, then answers once it holds the name and keeps the connection open:

```json
{"id":"<client-id>","result":{"session":{...}}}
```

`session` is the row of `session.list`, with this hold as its `holder`. `pid` is the process that holds the name and `command` what it runs, empty when it runs none; they are what `holder` shows. The name is held until the connection closes; invokes that name the session meanwhile wait behind it. Nothing else is sent. A name with no record, or a record that does not read → `SessionStoreError`.

### `resource.list`

**params** `{"token"}`. **result** `{"resources":[{"path","size","mtime"}]}`.

`path` is relative to the working directory; `mtime` is ISO8601. Sorted by path.

### `resource.read`

Read one file under the working directory. An absolute path, a `..` part, a hidden part and a link leading out are rejected by the daemon; oversize bodies are truncated and `truncated=true`.

**params**

| Field | Req | Notes |
|-------|-----|-------|
| `token` | ✅ | any authenticated token |
| `path` | ✅ | relative to the working directory |
| `maximum_bytes` | no | truncation cap, a positive integer; default 64 KiB |

**result** `{"path","body","size","truncated"}`. `size` is the bytes the file holds. A truncated `body` is the whole characters from the file's beginning that fit in `maximum_bytes`, and nothing beside them.

### `policy.list`

**params** `{"token"}`. **result** `{"policy":{"<principal-pattern>":["<workflow-pattern>"]},"failures":[{"path","reason","mtime"}]}`. `failures` lists policy files that couldn't be loaded (same convention as `schedule.list`).

### `policy.check`

**params** `{"token","principal","workflow"}`. **result** `{"principal","workflow","allowed":bool}`.

### `token.issue`

**params** `{"token","principal"}`. **result** `{"token","principal"}`.

Requires a presented token and mints under attenuation: only `system:admin` / `admin:*` presenters may delegate (section 5). Issuable principals: `system:runner`, `system:admin`, `admin:*`.

### `hook.call`

**params** `{"token","hook","payload"}`. **result** `{"output","exit_code"}`.

`hook` is the name the daemon gave one agent process's hooks, and `payload` the hook's input as the backend wrote it. The daemon runs the tool handlers of the `invoke` the process runs for and answers with what the hook process writes and exits with. A name no process waits under fails with `BackendHookUnknown`.

### `daemon.reload`

Re-read the daemon's `config.toml` and put in force what a running daemon can take (section 1, *Reloading the config*). A `service:*` token is refused as a `cli:*` one is. A file the daemon refuses fails with `ConfigError` and changes nothing. Reloads run one at a time, in the order they came.

**params** `{"token"}`. **result**

```json
{"applied":["permission.review.claude-cli","service.slack"],
 "restart":["session.retention_days"],
 "skipped":[{"table":"provider.local","reason":"openai-compat requires 'endpoint', the base URL"}],
 "services":{"added":["slack"],"removed":[],"changed":[]}}
```

`applied` and `restart` hold keys of `daemon.status`, sorted: `applied` the ones whose value this reload changed, one that is gone included, and `restart` the ones whose value in the file is not the one in force, at every reload until the daemon restarts. A service is in `applied` where any of its settings changed, and `session.compaction_prompt` where the text of its file did. `skipped` holds the tables that declare nothing: a provider the daemon cannot build and a service without a `command`.

### `service.send`

Send a payload to a registered external service.

**params** `{"token","service","payload","async":bool?}`.

**result**: `async=false` gives the service's ack result (service-defined), and fails with `ServiceFailed` where the service answers with an error, and with `ServiceUnavailable` where none of the name is registered or it leaves without answering. `async=true`: `{"service","message_id","status":"dispatched"}`.

### `service.list`

**params** `{"token"}`. **result** `{"services":[{"service","schema"?}]}`: registered external services only, sorted by name; `schema` is present only when the service advertised one.

### `service.register` (streaming)

Register an external service on a long-lived connection.

**params** `{"token","service","schema":object?}`. The service name is bound to the verified principal: a `service:<name>` token may only register as that service (mismatch fails loud), `cli:*` is rejected (a workflow subprocess cannot register a service), operator principals may register any name.

**flow**

```
client → daemon : {"method":"service.register","params":{...}}
daemon → client : {"id":<req.id>,"result":{"registered":true,"service":"..."}}   ← ack
daemon → client : {"kind":"service.message","service","message_id",
                   "envelope":{...},"payload":{...}}                            ← repeats
daemon → client : {"kind":"service.message_cancelled","service","message_id"}   ← no one waits for it any more
client → daemon : {"method":"service.ack","params":{...}}                       ← same connection
```

The `envelope` carries forge's server-side coordinates: `{run_id, origin, root_id?, id?, correlator?, principal}`. `principal` is who sent the message: `cli:<path>` for a run, whoever started it, or an operator, for whom `run_id` is empty. The `payload` is caller-sent and opaque to forge. Closing the connection unregisters the service, and a call that waits for its answer fails with `ServiceUnavailable`. The last to register a name has it: the daemon closes the connection that had it.

A `service.message_cancelled` follows a `service.message` whose caller stopped waiting before the answer came: its run was cancelled, its `timeout` was over, or its connection closed. It comes once, after its message, and says only that no one reads the answer: whether to stop the work is the service's to decide. An ack that comes after it is taken and dropped. A message sent with `async` has no one waiting, so none follows it.

### `service.ack`

Acknowledge a processed `service.message`.

**params** `{"token","service","message_id","result":object?}`, or `"error"`, an object whose `message` says what failed, instead of `"result"`. **result** `{"ok":true}`. A `result` or an `error` that is not an object is refused with `ProtocolError`, and the message it answers fails with `ServiceFailed`. Same principal↔service binding as register: a `service:<name>` token cannot deliver results for another service.

### `service.run` / `service.shutdown` / `service.restart`

Start / stop / restart a managed service (a `[service.<name>]` entry in `config.toml`). Operator methods: a `cli:*` token is rejected; a `service:<name>` token may only act on its own name.

**params** `{"token","name"}`. **result** is the service's status record: `{"name","state","auto_spawn","crashes","pid"?,"started_at"?,"last_exit_code"?}`.

### `service.status`

**params** `{"token"}` (any authenticated token). **result** `{"services":[{...status record...,"registered":bool}]}`, one row per managed service; `registered` is whether a live service of that name is currently registered on the service bus.

---

## 5. Authentication

Every RPC carries a bearer token in `params.token`. The token *is* the request's identity: forge verifies its signature and reads `principal` from its claims; it never inspects who the OS-level caller is. A request without a valid token is rejected. forge does not mint a token on the caller's behalf: the token is supplied as input (`--token` / `FORGE_ACCESS_TOKEN`), obtained beforehand from `token.issue` (which itself requires a token) or, for the very first token, from the daemon's boot fd handed to its launcher.

### Token model

The daemon signs tokens with a random seed minted at boot and held only in memory: `base64(claims).base64(HMAC-SHA256(claims, seed))`. Claims carry the `principal` and, for workflow-subprocess tokens, a `run_id`.

- Unforgeable: only forge knows the seed.
- Revocation by restart: a daemon restart rotates the seed, invalidating every outstanding token. A rejected token surfaces as `TokenRejected` (CLI exit 6); the holder re-issues and retries.
- A run's token starts work only while the run lives. Once the run has ended, `workflow.dispatch`, `workflow.dispatch_stream`, `service.send` and every call the dispatch ACL gates (`schedule.create`, `schedule.set_enabled`, `schedule.delete`, `workflow.cancel` of a live run) refuse it with `TokenRejected`. The calls that read, and `job.*`, still take it.

### Carrying the token

- **Workflow subprocess**: the daemon mints a `cli:<path>` token at spawn and injects it as `FORGE_ACCESS_TOKEN`. Never issuable over RPC.
- **admin**: the daemon's launcher; receives the boot-minted `system:admin` token over an inherited fd (`FORGE_BOOTSTRAP_FD`) and delegates from it.
- **runner / managed services**: receive an injected `FORGE_ACCESS_TOKEN` from their launcher (admin issues `system:runner` for the runner; the supervisor injects `service:<name>` for managed services). They do not self-issue. On `TokenRejected` (forge restart) the launcher re-mints and respawns them.

### Issuing tokens (`token.issue`)

`token.issue` is a normal authenticated RPC: it requires a presented token and mints under attenuation, and **both** of these must hold:

1. the requested principal is in the issuable set (`isIssuable`), and
2. the presenter's principal may delegate it (`canIssue`); only `system:admin` and `admin:<user>` qualify.

A workflow subprocess only ever holds a `cli:*` token (minted for its run, whoever started that), and `cli:*` may delegate nothing, so an LLM cannot escalate with the token it holds, regardless of how it reaches the socket. There is no peer-credential gate; the unforgeable token *is* the identity.

The bootstrap exception is the boot mint, not this RPC: at startup the daemon mints one `system:admin` token, writes it to the fd named by `FORGE_BOOTSTRAP_FD` (its launcher's pipe) and closes the fd. The token is not written to disk or to a child's environment, so whoever launches the daemon holds the first token. With no such fd and an interactive tty, the daemon prints the token to stdout; otherwise it withholds the token.

Issuable principals: `system:runner`, `system:admin`, `admin:*`, each stated explicitly by the issuer (no default). `cli:<path>` tokens are minted internally at workflow-subprocess spawn, never over RPC.

### Principal classes

| Principal | Origin |
|-----------|--------|
| `cli:<path>` | a run of the workflow at that path, whoever started it, and its subprocesses (daemon mints at spawn) |
| `service:<name>` | managed service subprocess (supervisor mints at spawn; never issuable over RPC). Bound to its own name on named service surfaces (service.register/ack/run/shutdown/restart) and refused on daemon.reload |
| `system:runner` | a runner process that dispatches workflows; issued over `token.issue` by an admin |
| `system:admin` | admin route (manual triggers); the daemon's boot token |
| `system:schedule:<id>` | the daemon's internal scheduler (repeating + one-shot fires), as the starter of the run |
| `admin:<user>` | a named admin, issued over `token.issue`; may delegate like `system:admin` |

---

## 6. Policy / ACL

Every dispatch is gated by the policy store: a `workflow.dispatch` from an operator, a runner or an admin, a schedule's fire, and a `dispatch` step inside a workflow.

A policy entry for a workflow holds whoever started it: the starter is asked only whether it may start the workflow, and the run then acts as `cli:<path>`. So letting a principal start a workflow lets it have done what that workflow may do.

- YAML files (`*.yaml`) under the policy dir (`[directory] policy`, default `<instanceHome>/policy`). Each file is a flat mapping of **principal patterns** to lists of **workflow-path patterns**.
- Multiple files are union-merged by principal key. Changes hot-reload on the next dispatch, without a daemon restart.
- No rules (empty or missing policy dir) → closed-by-default → **every** `workflow.dispatch` denied.

**Pattern matching**

| Pattern | Matches |
|---------|---------|
| `cli:bot/response.yaml` | exact |
| `cli:*` | class wildcard |
| `*` | global wildcard |

Workflow-path patterns support exact, a trailing `*` (`bot/*` is every workflow under `bot/`), and `*`.

Inline specs (`workflow.dispatch` with `spec`) are anonymous: the caller cannot choose a path, so they are gated under the fixed sigil `<inline>`, and each such run acts as `cli:<inline>`.

```yaml
"system:*":     ["*"]
"cli:bot/response.yaml": ["automation/bank-jira-sync.yaml", "<inline>"]
```

Inspect with `forge policy list` / `forge policy check`.

---

## 7. Error types

The error envelope is `{"type": "<ErrorType>", "message": "<text>"}` and the fields a type carries beside them. A failed run's `error`, in a `workflow.dispatch` result and in a stream's `workflow.result`, is the same object, and a `workflow.event` names a failure by the same type. A run or a step that fails with a failure of the language (such as `aborted`, `cast_refused`, `concurrent_failed`) is typed by the name the language gives it, the name a workflow's `catch` reads, and carries the details a `catch` reads beside its type. A `shell`, `invoke`, `dispatch` or `send` that runs past its `timeout` fails with Forge's deadline failure, typed `timeout` and read by a `catch` under that name. A Forge failure that a workflow's `catch` may take keeps its Forge type on the wire; its row names the type the `catch` reads. Any other failure that is none of the types below is `InternalError` with its text. A failure that a run can meet as well keeps its type when a request meets it: `resource.read` answers `ResourceError` as a `resource` step does, and `workflow.dispatch` answers `WorkflowNotFound` as a `dispatch` step does. A request whose payload is malformed, or whose id is invalid, taken or missing in a store only requests reach, is refused with `ProtocolError`.

| Type | Meaning |
|------|---------|
| `ConfigError` | the `--config` file is not there, or `config.toml` is not TOML, has a key the loader does not read, a value of another type than its key takes, an empty path, a compaction prompt whose file does not read or holds nothing, or a permission that holds an option Forge writes itself or a command pattern that does not parse (`daemon.reload`; `serve` exits with it). Fix the file; a retry meets the same refusal |
| `BackendTimeout` | a backend call exceeded its timeout; a retry candidate |
| `BackendNonzeroExit` | a backend exited non-zero (also carries `exit_code`, `stderr`, `stdout`); a `catch` reads it as `nonzero_exit` |
| `BackendUnavailable` | a backend could not be reached (e.g. an OpenAI-compatible endpoint refused or errored) |
| `MalformedOutput` | a backend response was not the promised shape |
| `BackendProtocolViolation` | a CLI backend's successful turn broke its stream: malformed frames, or no terminal result |
| `IncompleteCompletion` | an agent turn ended without completing (a `finish_reason` such as `length` or `content_filter`), so its answer is a fragment |
| `BackendNotRegistered` | an `invoke` names a provider no backend is registered for, or names none while there is not exactly one backend |
| `WorkflowNotFound` | no file at that path (`workflow.dispatch`, `workflow.describe`, `schedule.create`, a `dispatch` step) |
| `ProtocolError` | the request's envelope or payload is malformed, or an id it names is invalid, taken or missing |
| `JobStoreError` | a job's file is there and does not read |
| `AgentValidationError` | an `invoke`'s agent cannot be built: its model does not read, its `permission` says nothing for its backend, or its `compact_mode` asks for a compaction the backend does not have; fix the workflow, or say the permission in `config.toml` |
| `SessionStoreError` | a session name is not path components of `[A-Za-z0-9._-]` (none starting with a dot, ending in `.json` or longer than 250 characters), no session is kept under it, its record does not read, or it is held (`session.delete`) |
| `BackendSessionNotKept` | an `invoke` names a `session` on a backend that does not keep one past the `invoke`; drop the name or use a backend that does |
| `BackendSessionLost` | a backend no longer has the conversation a session names. An `invoke` does not surface it: taking up a kept session, the name starts a new conversation and the daemon logs `session.lost`; later in the body the turn fails with the backend's `BackendNonzeroExit` |
| `BackendHookUnknown` | `hook.call` named a hook no agent process waits under: the turn it ran in is over |
| `BackendHookUnsupported` | an `invoke` brings a tool handler its backend's hooks do not carry: `codex` would not run Forge's hooks under the turn's settings, or a `tool_start` returned `allow` to a `codex` call; the message says which |
| `BackendAttachmentUnsupported` | an `agent` step's `attachments` hold a file of a kind its backend does not take; the message says the file, its kind and what the backend takes. Hand the file in a kind it takes, or use a backend that takes it |
| `AgentSessionMissing` | an `agent` step ran outside an `invoke`, where no agent session is open; fix the workflow |
| `ResourceError` | a file cannot be given: a path with an empty, `.` or `..` part, a workflow path spelled `<inline>`, a `resource.read` path that is absolute, hidden or led out by a link, a missing or unreadable file, a `resource` template with a name no input has or a `${` that is never closed |
| `ServiceFailed` | the service handling a `service.send` or a `send` step answered with an error, whose message this is, or with what is not an object; a `catch` reads it as `service_failed` |
| `ServiceUnavailable` | no service of the name a `service.send` or a `send` step gives is registered, or the one that held the message is gone before it answered; a `catch` reads it as `service_unavailable` |
| `TokenRejected` | token failed verification; re-issue it and retry once |
| `UnknownMethod` | the daemon does not know the method name |
| `PolicyDenied` | the principal may not dispatch/control that workflow (policy/*.yaml); a retry meets the same refusal |
| `WorkflowValidationError` | a workflow, a file or an inline spec, does not load, has no public `main`, or does not build; fix the workflow |
| `OutputResolutionError` | an `extract` step's text does not hold what its `outputs` asks (no JSON, a missing mandatory path, a regex that does not match, a value that does not coerce); a `catch` reads it as `extract_refused` |
| `OutputDeclarationError` | an `extract` step's `outputs` is no extractor declaration (a dictionary that is no extractor, the key `_raw`, a path or a regex that does not parse, a `default` its `type` does not read); fix the spec |
| `DaemonShuttingDown` | the daemon is draining for shutdown: it starts no new run (`workflow.dispatch`, a schedule's fire) and no service (`service.run`, `service.restart`) |
| `RunCapExceeded` | the run cap is saturated (backpressure); a later retry can succeed |
| `RunCancelled` | the run was cancelled (`workflow.cancel`, the connection of a `workflow.dispatch` that waits for it dropping, a later fire of a `replace` schedule, or the daemon shutting down) |
| `InputValidationError` | a run's inputs do not fit what its `main` declares: a name it does not declare, nothing for a parameter that is not Optional, or a value of another type. The run fails before any statement runs; a `dispatch` step whose child refuses its inputs faults, with `ChildRunFaulted`, past any `catch` |
| `InternalError` | a failure neither Forge nor the language names (an error of the system); the message is its text |
| `ChildRunFailed` | a `dispatch` step's child run failed at its work: a failure a `catch` could take, or a backend that gave no answer; the message carries the child's error type, and a `catch` reads it as `child_run_failed` |
| `ChildRunFaulted` | a `dispatch` step's child run failed with a defect or a refusal of Forge's (an `InputValidationError`, a `WorkflowNotFound`, a `RunCapExceeded`, an `InternalError`, and the like); the message carries the child's error type. A `catch` does not take it |
| `ChildRunCancelled` | a `dispatch` step's child run was cancelled. A `catch` does not take it |
| `UnwritableValue` | the value a run returned has no JSON form (a procedure, or a dictionary two of whose keys are spelled as one text); the run fails with it |
