# Running an instance

An instance is one daemon with a name, and a folder of its own, its home: `~/.config/forge/<name>`. Workflows are in `document/` of the home, the policy in `policy/`, the logs in `log/`, and what outlives a restart in `state/`. Two instances share nothing, so try things out in one and work in another. This page starts one and looks after it. [Workflow.md](Workflow.md) says how to write what it runs.

What a command takes and how it exits is [FORGE-30](../spec/engine/FORGE-30/SPEC.md), and `--help` of each prints its options. What a program sends to the socket in their place is [FORGE-19](../spec/engine/FORGE-19/SPEC.md).

## Start one

```sh
mkdir -p ~/.config/forge/dev/document
forge serve --instance dev
```

The daemon stays in the terminal. Put a first workflow into `document/`, such as the [`greet.yaml`](Workflow.md#one-file) of the other page. In another terminal, name the instance once, and every command finds the daemon:

```sh
export FORGE_INSTANCE=dev
forge status
forge workflow dispatch greet.yaml
```

You need neither a configuration nor a permission for this. The daemon runs as you, so what you ask of it is asked by whoever runs the instance, and that is allowed everything. What a workflow starts is somebody else, and may start [what you say](#say-who-may-start-what).

To have an agent of your own rather than a workflow, go on with [Ember.md](Ember.md#light-it).

`forge status --wait` returns once the daemon has started its services, and exits 1 where one is not there. Of a service with `spawn_on_send` it waits for the registration, and of any other only for the process. `Ctrl-C` or `SIGTERM` ends the daemon and the runs it has. The home and the life of a daemon are [FORGE-28](../spec/engine/FORGE-28/SPEC.md).

## Write a first configuration

`config.toml` in the home says what differs from the defaults, and an instance without one runs too. These are the keys most instances write:

```toml
[directory]
working = "~/work/automation"   # where workflows are, in place of document/

[pool]
maximum_concurrent_steps = 4    # commands and turns at once

[session]
context_limit = 200000          # tokens past which a named conversation is summed up
```

A key that is misspelled keeps the daemon from starting, and it says which. `forge status` prints every value in force and where it is from. After a change, `forge reload` puts in force what it can and names what waits for a restart. A run that has begun its session keeps what it began with. Every key, with its default and its variable, is in [FORGE-28](../spec/engine/FORGE-28/SPEC.md#the-configuration).

## Choose backends and permissions

Without a `[provider.<name>]` table the instance has one backend, the `claude` command. With one it has those you write, so write `claude` too. The name is what a workflow puts under `model`. With two or more backends, set `[session] default_model` (`<provider>` or `<provider>:<model>`) if workflows may leave `model` out.

```toml
[provider.claude]
kind = "claude"

[provider.antigravity]
kind = "agy"

[provider.local]
kind = "openai-compat"
endpoint = "http://localhost:11434/v1"

[permission.review]
claude = ["--tools", "Read,Grep,Glob,Bash", "--allowedTools", "Bash(git *)", "--permission-mode", "dontAsk"]
agy = ["--settings", '{"agentMode":"","toolPermission":"request-review","permissions":{"allow":["read_file(*)","command(git)"],"deny":["command(git push)","command(regex:git -C .* push)"]}}']
openai-compat = ["git *"]

[permission.none]
claude = ["--tools", "", "--disallowedTools", "Read(//**)"]
openai-compat = []
```

A permission says what an agent may do, in the words of each kind of backend: arguments for a command, and patterns of commands for an endpoint. Its keys are kinds and not the names of your providers, so `claude` there speaks for every provider of that kind. What you allow `claude` holds it back only together with a `--permission-mode` such as `dontAsk`: without one it goes by the mode your own `claude` is set to, and that may let it run anything. An agent of `claude` without a tool still reads the files its prompt names after an `@`, which the last words of `none` keep it from. `agy` compares a rule with a command word by word from the beginning, so `command(git push)` is not about `git -C <path> push`, which the rule after it is. Neither was seen to stop a `git push $(...)` where everything else is allowed, since `agy` then compares the whole line. So allow what an agent needs, as here, and where a command must not run whatever its spelling, deny it in a [`tool_start`](Workflow.md#handle-the-events-of-a-session) handler. A search of the web has no rule: what keeps an agent of `agy` from one is an agent definition that lists its tools, as those of `read` and `write` do. The key of an endpoint is read from a variable of the daemon, `FORGE_PROVIDER_LOCAL_API_KEY` here. Both tables are [FORGE-28](../spec/engine/FORGE-28/SPEC.md#backends).

`forge provider status` (or `forge provider status <name>`) reports what each configured provider can say about its installation, login, and remaining quota, in grouped blocks or `--json` (RPC `provider.status`). Probes are cached in memory for 60 seconds and time out after 10 seconds, keeping any previously known value beside the error. Email addresses and organization identifiers are never included. What each kind reports is in [FORGE-32](../spec/engine/FORGE-32/SPEC.md).

## Say who may start what

Every run acts as its own workflow, `cli:<path>`, whoever started it. The policy gives for each who asks the workflows they may start, and what it does not give is refused. You are not in it: it is not asked of whoever runs the instance. All `.yaml` files in `policy/` count together, and a change holds from the next start.

```yaml
"system:schedule:*": [greet.yaml, "nightly/*"]
"cli:sign.yaml": [greet.yaml]
```

`forge policy check cli:sign.yaml greet.yaml` tells whether a start is allowed. Paths are compared as they are written, so name a workflow the same way everywhere. A file that does not read grants nothing, and a pattern that is none, such as `cli:agent/*`, is left out: `forge status` says which.

A token says who asks, where that is not you. A run and a service are given theirs by the daemon, in `FORGE_ACCESS_TOKEN`. For anybody else, issue one. `forge token issue admin:kim` is for whoever runs the instance beside you: it may do all you may, under a name of its own. `forge token issue system:runner` is for a program that runs workflows for others: it starts what the policy grants it, and may look after the services and reload the configuration as well. All tokens end with the daemon. A command that exits with 6 holds one of a daemon that is gone: give it a new one, or, where it is you who asks, `unset FORGE_ACCESS_TOKEN`.

A program of yours that drops its token, or was started by one that does not hand on its variables, asks as you, as it could write your policy. So say in its [permission](#choose-backends-and-permissions) what an agent may run: one that may run `forge workflow dispatch *` alone keeps to its policy, and one that may run anything keeps to nothing. `forge *` is as wide as that, since `forge session hold <name> -- <command>` runs any command. Who may ask what, and the patterns, are [FORGE-29](../spec/engine/FORGE-29/SPEC.md).

## Start something at a time

What is to happen every day is written in `config.toml`, and is there for as long as it is written:

```toml
[schedule.morning]
workflow = "greet.yaml"
at = "09:00"
days = ["mon", "fri"]
timezone = "Asia/Seoul"
inputs = { who = "Monday" }
```

`forge reload` puts it in force, and `forge schedule list` shows when it fires next. `every = "1h"` stands in the place of `at`, `days` and `timezone` together. Where nothing fires, `forge status` says what is wrong with the table. To pause it, `forge schedule disable morning`, which holds through restarts and changes of the table until `forge schedule enable morning`. To be rid of it, take it out of the file and reload. If you had made one under the same id with the command below, that one is back then.

For what a program or you want for a while, there is a command:

```sh
forge schedule create --id tidy --workflow greet.yaml --every 1h --concurrency skip
forge schedule create --workflow greet.yaml --after 30m
forge schedule update tidy --every 2h
forge schedule list
```

`--concurrency skip` passes over a fire while the run before it still goes. Such a schedule stays through restarts until you delete it. `update` changes when it fires, its `--inputs` or its `--concurrency`, and leaves the rest as it was. The daemon keeps each in a file under `state/schedule/`. If you change one of those by hand, run `forge reload` before anything else: until then the schedule fires as it was, and the next command that changes it overwrites your file.

What you write or make fires without a line in the policy. One that a workflow makes asks the policy as itself, `system:schedule:<id>`, and needs a line of its own such as the one above. Without it each fire is denied, which `forge schedule list` shows. Triggers and fires are [FORGE-31](../spec/engine/FORGE-31/SPEC.md).

## Watch what runs

`forge workflow dispatch` waits for the answer, and interrupting it cancels the run. With `--async` it prints the `run_id` and leaves, and with `--stream` it prints each step and what the agent says as it happens. Whoever stops reading that for long is cut off: the command exits 5, and the run goes on. `forge workflow watch <run-id>` follows a run that somebody else started, `forge workflow cancel <run-id>` ends it, and `forge workflow health` says why nothing moves. What happened before is in `log/forge.log.jsonl`.

A run that failed has `"status": "failed"` in its answer, and the command still exits with 0. A script reads `--json`. What is told of a run is [FORGE-14](../spec/engine/FORGE-14/SPEC.md).

## Run a service

A service is a program that stays up and answers what is sent to it. Three come with Forge and run without your doing: the [inbox](Inbox.md) for what is asked of a person, the [mailbox](Mailbox.md) for letters between agents and [`job`](Job.md) for records of work. The daemon starts one of your own once `config.toml` names it, and looks after it:

```toml
[service.greeter]
command = ["bin/greeter"]
```

`forge reload` starts it, and `forge service status` tells how it does. With `spawn_on_send = true` in the table it does not start with the daemon but with the first thing sent to it, which waits until the service is there. Its output is in `state/services/greeter.log`. One that ends within a minute has failed and is left alone until `forge service run greeter`, and `forge status` says why. One that ran for longer is started again, or, with `spawn_on_send`, waits for the next thing sent, as does one that had registered and ends with 0. A program of yours becomes a service by running [`forge service register`](../spec/engine/FORGE-30/SPEC.md#registering-a-service) and speaking JSON with it over standard input and output. The keys of the table are [FORGE-26](../spec/engine/FORGE-26/SPEC.md#services-the-daemon-looks-after).

## The packages

A folder that carries workflows and services under one name is a package. A daemon finds those in `lib/forge/package/` beside the folder of the program without a configuration. Their workflows are called `<name>:<path>`, and `[package.<name>]` with `enabled = false` in `config.toml` turns one off. [Package.md](Package.md) says how to use one and how to make one of what you have.

## Commands

| command | what it does | spec |
|---|---|---|
| `forge serve` | runs the daemon | [FORGE-28](../spec/engine/FORGE-28/SPEC.md) |
| `forge status`, `forge reload` | shows the daemon, what is missing and its values, reads `config.toml` again | [FORGE-28](../spec/engine/FORGE-28/SPEC.md) |
| `forge workflow check`, `describe` | reads a file as the daemon does, shows its inputs | [FORGE-30](../spec/engine/FORGE-30/SPEC.md#checking-a-file), [FORGE-2](../spec/engine/FORGE-2/SPEC.md#describing-one) |
| `forge workflow dispatch` | starts a workflow | [FORGE-2](../spec/engine/FORGE-2/SPEC.md#starting-one) |
| `forge workflow active`, `watch`, `cancel`, `health` | follows runs and ends them | [FORGE-14](../spec/engine/FORGE-14/SPEC.md) |
| `forge session list`, `show`, `delete` | looks after named conversations | [FORGE-21](../spec/engine/FORGE-21/SPEC.md#reading-and-dropping-what-is-kept) |
| `forge session hold <name> -- <command>` | keeps runs out of a conversation while you are in it | [FORGE-21](../spec/engine/FORGE-21/SPEC.md#reading-and-dropping-what-is-kept) |
| `forge provider status [<name>]` | shows each provider's version, login, and remaining quota | [FORGE-32](../spec/engine/FORGE-32/SPEC.md) |
| `forge schedule create`, `list`, `update`, `disable`, `enable`, `delete` | starts workflows at a time | [FORGE-31](../spec/engine/FORGE-31/SPEC.md) |
| `forge service status`, `run`, `restart`, `send` | looks after services and speaks to them | [FORGE-26](../spec/engine/FORGE-26/SPEC.md) |
| `forge policy check`, `forge token issue` | asks the policy, makes a token | [FORGE-29](../spec/engine/FORGE-29/SPEC.md) |
| `forge resource list`, `read` | shows the files of the working directory | [FORGE-16](../spec/engine/FORGE-16/SPEC.md#the-files-of-the-working-directory) |
