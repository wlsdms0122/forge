# FORGE-28: An instance and its configuration

Status: accepted
Supersedes: FORGE-25
Release: 0.19.0

## Summary

An instance is one daemon with a name, a folder and a socket of its own. This spec says how the folder and the socket are found, what the configuration may write and where each value comes from, what a running daemon takes of a file that has changed, how a daemon tells of itself and whether all that is written for it is there, and how it starts and ends.

## Motivation

A workflow, a schedule and a person at a terminal have to reach the same daemon, and two daemons on one machine must not reach into each other. Were the socket a value of the configuration, whoever wants to call a daemon would first have to read its file, and would miss it where the two read different ones. A value that is misspelled and passed over in silence is worse than none: the daemon runs, under a limit nobody wrote. The same holds of a service that is written and did not start. A daemon answers before its services are there, so whoever starts one has to learn when it is ready, and, where it is not, what is missing.

## Rules

### The instance and its home

The name of an instance is one or more of `A` to `Z`, `a` to `z`, `0` to `9`, `.`, `_` and `-`, and is neither `.` nor `..`. Its home is the folder `forge/<name>` under `XDG_CONFIG_HOME`, or under `~/.config` where that is unset or empty.

The home of the user, which a `~` at the beginning of a path is, is the folder `HOME` names, or that of the account where `HOME` is unset or empty. It is so in `XDG_CONFIG_HOME`, in `FORGE_SOCKET` and in every path of the configuration.

| in the home | what it is |
|---|---|
| `forged.sock` | the socket the daemon answers at |
| `forged.lock` | held by the daemon while it lives |
| `runtime.json` | what the daemon writes of itself while it lives |
| `config.toml` | the configuration |
| `state/` | what outlives a restart |
| `document/`, `policy/`, `log/` | the working directory, the policy and the logs, where the configuration names no other |

The socket and `state/` are the instance's, and no configuration moves them.

### Finding the daemon

| who | the socket |
|---|---|
| `forge serve` | that of the instance `--instance` names, or else `FORGE_INSTANCE`, or else `default` |
| a client | that of the instance `--instance` names, or else the path in `FORGE_SOCKET`, or else that of the instance `FORGE_INSTANCE` names, or else that of `default` |

A client reads no configuration. An option or a variable above that is empty is as one that is not given. A name that is none, and a path too long for a socket of the system, end the command before it reaches or starts anything.

### The configuration

The daemon reads one file: the one `--config` names, or else `config.toml` in the home, where there is one. A file that `--config` names and that is not there is refused with `ConfigError`.

A value is the file's, or else that of its variable, or else its default. What is written is read or refused: a file that is not TOML, a table or a key that is not below, a value that is not what its key takes, and a variable whose text is not, are refused with `ConfigError`, which names the table and the key, or the variable. A variable that is empty is unset.

| key | takes | default | variable | read |
|---|---|---|---|---|
| `[directory]` `working` | a path | `document` | `FORGE_WORKING_DIRECTORY` | at the start |
| `[directory]` `policy` | a path | `policy` | `FORGE_POLICY_DIRECTORY` | at the start |
| `[directory]` `package` | a path | the packages that ship | `FORGE_PACKAGE_DIRECTORY` | at the start |
| `[log]` `jsonl` | a path | `log/forge.log.jsonl` | `FORGE_LOG_JSONL` | at the start |
| `[log]` `error` | a path | `log/error.log` | `FORGE_ERROR_LOG` | at the start |
| `[log]` `maximum_bytes` | an integer | 52428800 | `FORGE_LOG_MAXIMUM_BYTES` | at the start |
| `[interceptors]` `logging` | a bool | `true` | | at the start |
| `[pool]` `maximum_concurrent_steps` | a positive integer | 10 | `FORGE_POOL_MAXIMUM_CONCURRENT_STEPS` | at a reload |
| `[pool]` `maximum_active_runs` | a positive integer | 256 | `FORGE_POOL_MAXIMUM_ACTIVE_RUNS` | at a reload |
| `[session]` `default_model` | `<provider>` or `<provider>:<model>` | none | `FORGE_SESSION_DEFAULT_MODEL` | at a reload |
| `[session]` `context_limit` | a positive integer | none | `FORGE_SESSION_CONTEXT_LIMIT` | at a reload |
| `[session]` `cold_compact_floor` | a positive integer | none | `FORGE_SESSION_COLD_COMPACT_FLOOR` | at a reload |
| `[session]` `retention_days` | a positive integer | 7 | `FORGE_SESSION_RETENTION_DAYS` | at the start |
| `[session]` `compaction_prompt` | the path of a text that is not blank | the one that ships | `FORGE_SESSION_COMPACTION_PROMPT` | at a reload |
| `[provider.<name>]` | a backend | one `claude` of the kind `claude` | | at a reload |
| `[permission.<name>]` | what a permission means | `read`, `write` and `full` | | at a reload |
| `[service.<name>]` | a program the daemon looks after | none, but for those a package brings | | at a reload |
| `[schedule.<name>]` | a workflow and when to start it | none, but for those a package brings | | at a reload |
| `[package.<name>]` | whether a package is there | each that is found | | at the start |

A path that is not absolute is under the folder of the file, or under the home where no file is read, and `~` at its beginning is [the home of the user](#the-instance-and-its-home). An empty path is none. A default path is under the home, but for that of the [packages](../FORGE-27/SPEC.md#where-packages-are).

The logs are [FORGE-14](../FORGE-14/SPEC.md#the-log)'s, and so are [the limits of `[pool]`](../FORGE-14/SPEC.md#limits). `default_model` is the `<provider>` or `<provider>:<model>` an `invoke` opens a new session with when it leaves `model` out: it is refused with `ConfigError` where its spelling is no model or its provider is not configured. The sizes and the prompt of `[session]` are [FORGE-34](../FORGE-34/SPEC.md)'s, `retention_days` is [FORGE-35](../FORGE-35/SPEC.md)'s, what a `[service.<name>]` may write is [FORGE-26](../FORGE-26/SPEC.md)'s, what a `[schedule.<name>]` may is [FORGE-31](../FORGE-31/SPEC.md#one-that-is-written)'s, and the packages are [FORGE-27](../FORGE-27/SPEC.md)'s.

`logging` says whether each request to an agent, its answer and its failure are written to the log.

### Backends

A `[provider.<name>]` table is a backend that goes by its name, which is written as [that of an instance](#the-instance-and-its-home). Any other refuses the file with `ConfigError`. Its `kind` says which, and beside it stand the settings of the kind, each a string.

| `kind` | what it is | settings |
|---|---|---|
| `claude` | the command `claude` | `executable`, `claude` where left out |
| `codex` | the command `codex` | `executable`, `codex` where left out |
| `agy` | the command `agy` of Antigravity | `executable`, `agy` where left out |
| `openai-compat` | an endpoint that speaks the OpenAI API | `endpoint`, its base URL, which it needs |

The key of an `openai-compat` endpoint is in the variable `FORGE_PROVIDER_<NAME>_API_KEY`, the name in upper case and otherwise as it is, and nowhere else. Two names that differ in nothing but case have one key.

The default backend is there where the file has no `[provider.<name>]` table.

**Skipped tables.** A provider without a kind, of a kind that is not above, without a setting it needs or with one its kind does not have, a service without a `command` or with an empty one, and a table that [gives no schedule](../FORGE-31/SPEC.md#one-that-is-written), declare nothing. The daemon goes on without them and says of each its table and the reason, on its standard error as it starts and in the answer of a reload. A provider that is skipped still counts as a table the file has. [What is not there of a package](../FORGE-27/SPEC.md#what-is-not-there) is told the same way.

### Permissions

A `[permission.<name>]` table says what a permission of that name is on each kind of backend. A key is a kind and not the name of a provider, so what it says holds for every provider of the kind. Its value is an array of strings in the words of that kind: for a command, arguments added to it, and for `openai-compat` the patterns of the commands the agent may run.

A pattern is a command and its arguments as words, and a command fits it where the words are the same. `["*"]` is every command and `[]` is none.

| in a pattern | what it is |
|---|---|
| blanks, tabs and line ends | what parts two words |
| `'...'` | the characters between as they are, a part of the word |
| `"..."` | the same, but that `\"` is a quote and `\\` a `\` |
| `\` and a character | the character, a part of the word |
| `*` as the last word | any words that follow, or none |

A quote or a `\` that is not finished, an empty word, a `*` that is quoted, first or before the last word, and a pattern without a word are refused with `ConfigError`.

| shipped name | on a command | on `openai-compat` |
|---|---|---|
| `read` | reads and searches files, and is refused the rest without being asked | `[]` |
| `write` | edits files in the working directory as well | `[]` |
| `full` | everything | `["*"]` |

A table of a shipped name replaces the kinds it writes and leaves the others.

The words handed to a command are its own, and Forge does not judge them, but for the options it writes itself. A permission that holds one of those is refused with `ConfigError`:

| kind | options that are Forge's |
|---|---|
| `claude` | `-p`, `--print`, `--model`, `--effort`, `--input-format`, `--output-format`, `--session-id`, `--resume`, `--settings` |
| `codex` | `--model`, `--json`, `--image`, `-i`, and a `-c` whose key is `model_reasoning_effort` or is under `hooks` or `shell_environment_policy` |
| `agy` | `-p`, `--print`, `--prompt`, `-i`, `--prompt-interactive`, `--model`, `--effort`, `--input-format`, `--output-format`, `-r`, `--resume`, `--conversation`, `-c`, `--continue`, `--server`, `--no-server` |

**Note.** The words of the shipped names follow the versions of the commands, so they are told by `daemon.status` and not here. What a command does with them is not Forge's, and no case holds it. Another spelling a command takes for one of Forge's options is not looked for. How a pattern is held to what a model asks is measured with the agents of [FORGE-35](../FORGE-35/SPEC.md).

### Reading it again

`daemon.reload` reads the file again and puts in force the keys the table says are read at a reload. It reads the files of the [schedules that were made](../FORGE-31/SPEC.md#its-file) again as well. It has no fields. A file that would keep a daemon from starting refuses the request with the same `ConfigError`, and nothing changes. Reloads happen one after the other, in the order they came. The variables stay those the daemon was started with.

| field of the answer | |
|---|---|
| `applied` | the keys whose value this reload changed, one that is gone among them |
| `restart` | the keys read at the start whose value a start would find to be another than the one in force |
| `skipped` | the skipped tables, each its `table` and the `reason` |
| `services` | the names of the services `added`, `removed` and `changed` |
| `schedules` | the ids of the schedules `added`, `removed` and `changed`, those that were made among them |

Keys are spelled and sorted as text, as `daemon.status` spells them. `session.compaction_prompt` is applied where the text of its file has changed, and a service or a schedule where any of its settings has.

An `invoke` keeps, to its end, the backend, the permission, the sizes and the prompt that were in force as it opened its session. A service that is added starts where it starts by itself, one that is removed is stopped, and one that changed runs on and takes its settings as it next starts.

### What the daemon tells of itself

`daemon.status` takes no token and has no fields.

| field of the answer | |
|---|---|
| `state` | [how the daemon stands](#how-the-daemon-stands) |
| `reasons` | what is not there though it was to be |
| `daemon` | `instance`, `version`, `socket`, `pid`, `started_at`, a [moment](../FORGE-19/SPEC.md#texts-and-moments), and `uptime_s`, in whole seconds |
| `config` | `toml`, the path of the file, null where none was read, and `values` |
| `runtime` | `schedules`, how many there are in `total` and how many `enabled`, and `services`, the rows of [`service.status`](../FORGE-26/SPEC.md) |

Each of `values` is a `key`, its `value` in force as text and its `source`.

| `source` | where the value is from |
|---|---|
| `toml` | the file |
| `environment (<variable>)` | the variable |
| `default` | the default |
| `package (<name>)` | the package of that name, which declares the service or the schedule |
| `instance` | the instance alone, which the keys `socket` and `state_directory` are |

A key is spelled as the file nests it, with dots: `directory.working`, `pool.maximum_active_runs`, `provider.<name>`, `permission.<name>.<kind>`, `service.<name>`, `schedule.<id>`, `package.<name>`. A key without a value has the text `(unset)`, and the prompt that ships is `(shipped)`. That a key of an endpoint is set is told, and the key is not.

`runtime.json` holds the `instance`, the `version`, the `socket`, the `pid` and `started_at` as well, and is what is left to read of a daemon that no longer answers.

### How the daemon stands

The `state` is the first of these that fits:

| `state` | |
|---|---|
| `stopping` | the daemon was asked to [end](#starting-and-ending) |
| `starting` | the daemon is starting, or a [service](../FORGE-26/SPEC.md#services-the-daemon-looks-after) is on its way |
| `degraded` | there are `reasons` |
| `ready` | nothing is on its way, and there are no `reasons` |

A service is on its way until its process has begun or could not be started, and one with `spawn_on_send` until it registers, for 10 seconds after its process began at most.

Each of `reasons` tells of one thing that is not in force, with the `reason`:

| in this order | named by | |
|---|---|---|
| a table that was [skipped](#backends) as the file was last read, those of the packages as [FORGE-27](../FORGE-27/SPEC.md#in-an-instance) says | `table`, spelled as a key is | |
| a service whose [status](../FORGE-26/SPEC.md#services-the-daemon-looks-after) has a `reason` | `table` | the `log_file` that the status gives |
| a file of a [schedule](../FORGE-31/SPEC.md#listing) that does not read or whose id another file has, or a folder of them that cannot be read | `schedule`, the `path` of the failure | |
| a [failure of the policy](../FORGE-29/SPEC.md#asking-the-policy) as its files are now: one that does not read, a pattern left out of one, or a folder of them that cannot be read | `policy`, the `path` of the failure | |

Those of a kind are in the order of their names. They are told in every `state`.

**Note.** A service that was shut down, one that is `waiting` and one that is started only as it is asked for are as they are to be, and no reason tells of them.

### Starting and ending

An instance has one daemon. A second one ends as it starts, and touches nothing of the first.

A daemon that cannot start, for its configuration or its socket among other reasons, says why on its standard error and exits 1.

`SIGINT` and `SIGTERM` ask a daemon to end. It starts no run and no service from then on, and refuses whoever asks for either with `DaemonShuttingDown`. What is sent to a service is refused as [FORGE-26](../FORGE-26/SPEC.md#waiting-for-a-service) says. It cancels the runs there are, stops its services once the runs are over, removes the socket and `runtime.json`, and exits 0. A signal that comes while it starts is heeded once it is up.

A daemon that is killed leaves both behind, and the next one starts over them.

### The variables a child is given

A process the daemon starts, for a run, for an agent or as a service, has the variables of the daemon and these:

| variable | |
|---|---|
| `FORGE_BIN` | the path of the `forge` that is the daemon, any link to it followed as the daemon starts, whose folder is the first of `PATH` as well |
| `FORGE_SOCKET` | the socket of the daemon |
| `FORGE_STATE` | the path of `state/` |
| `FORGE_ACCESS_TOKEN` | the [token](../FORGE-29/SPEC.md) the process speaks with |

### A token for whoever starts it

A program that starts a daemon and names a descriptor in `FORGE_BOOTSTRAP_FD` is given a [token](../FORGE-29/SPEC.md) of `system:admin`: as the daemon answers, it is written there with a line feed, and the descriptor is closed. Where none is open under the number, the token is lost, and standard error says so. Where the variable is unset or no number, there is no such token.

## Interactions

What an instance keeps in `state/` is said where each thing is: named sessions in [FORGE-35](../FORGE-35/SPEC.md), services in [FORGE-26](../FORGE-26/SPEC.md) and schedules in [FORGE-31](../FORGE-31/SPEC.md). A permission is the name [FORGE-1](../FORGE-1/SPEC.md#backends) gives as the example of a meaning the configuration holds.

## Alternatives considered

- **The socket as a key of the configuration.** A client would have to find and read the file of a daemon before it could call it.
- **The home of the account, whatever `HOME` says.** Whoever moves `HOME` to try something apart would reach the daemon of the account, while the shell, and the programs beside forge, look in the new home.
- **Passing over what the file writes and the daemon does not know.** A key misspelled would leave its default in force, and nobody would be told.
- **A shipped permission for each thing a tool does.** What a tool does is the backend's, and the names would follow every backend's changes.
- **A kind named by its program and by how it is reached**, as `claude-cli`. The program would go by two names, and nothing would be told apart by it: a provider may be named so as well.
- **Calling a daemon ready as it answers.** It answers while its services start, and whoever started it would not learn that one of them did not.
- **Asking of every service that it registers.** A program may stand beside the daemon and take nothing, and only `spawn_on_send` says that one does.
- **Telling the end of a log among the reasons.** What a program writes may hold a secret, and `daemon.status` takes no token.
- **Putting a changed directory in force at a reload.** A run reads its files as it goes, and would read half of them from one place and half from another.

## Notes

**Note.** What no case holds: a daemon whose `HOME` is empty, since its home is among the files of whoever runs the case, and a client is asked in its place; a signal that comes during the start, the state `stopping`, and `DaemonShuttingDown`, since a case cannot hold a daemon at either moment; `SIGINT`, which a shell keeps from what it starts beside itself; and the order of two reloads, whose answers may be the same.
