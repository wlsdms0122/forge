# Running an instance

An instance is one daemon with a name, and a folder of its own, its home: `~/.config/forge/<name>`. Workflows are in `document/` of the home, the policy in `policy/`, the logs in `log/`, and what outlives a restart in `state/`. Two instances share nothing, so try things out in one and work in another. This page starts one and looks after it. [Workflow.md](Workflow.md) says how to write what it runs.

What a command takes and how it exits is [FORGE-20](../spec/engine/FORGE-20/SPEC.md), and `--help` of each prints its options. What a program sends to the socket in their place is [FORGE-19](../spec/engine/FORGE-19/SPEC.md).

## Start one

A daemon starts nothing that its policy does not allow, so write that first. This lets you, the admin, start everything:

```sh
mkdir -p ~/.config/forge/dev/document ~/.config/forge/dev/policy
echo '"system:admin": ["*"]' > ~/.config/forge/dev/policy/main.yaml
forge serve --instance dev
```

The daemon stays in the terminal and prints its first token there. In another terminal, name the instance and the token once, and every command finds the daemon:

```sh
export FORGE_INSTANCE=dev FORGE_ACCESS_TOKEN=<the token>
forge status
forge workflow dispatch greet.yaml
```

A program that starts the daemon has no terminal to read. It sets `FORGE_BOOTSTRAP_FD` to the number of a descriptor, and the token is written there. `forge status --wait` returns once the daemon has started its services, and exits 1 where one is not there. Of a service with `spawn_on_send` it waits for the registration, and of any other only for the process. `Ctrl-C` or `SIGTERM` ends the daemon and the runs it has. The home and the life of a daemon are [FORGE-28](../spec/engine/FORGE-28/SPEC.md).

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

Without a `[provider.<name>]` table the instance has one backend, the `claude` command. With one it has those you write, so write `claude` too. The name is what a workflow puts under `model`.

```toml
[provider.claude]
kind = "claude"

[provider.local]
kind = "openai-compat"
endpoint = "http://localhost:11434/v1"

[permission.review]
claude = ["--tools", "Read,Grep,Glob,Bash", "--allowedTools", "Bash(git *)", "--permission-mode", "dontAsk"]
openai-compat = ["git *"]

[permission.none]
claude = ["--tools", "", "--disallowedTools", "Read(//**)"]
openai-compat = []
```

A permission says what an agent may do, in the words of each kind of backend: arguments for a command, and patterns of commands for an endpoint. Its keys are kinds and not the names of your providers, so `claude` there speaks for every provider of that kind. An agent of `claude` without a tool still reads the files its prompt names after an `@`, which the last words of `none` keep it from. The key of an endpoint is read from a variable of the daemon, `FORGE_PROVIDER_LOCAL_API_KEY` here. Both tables are [FORGE-28](../spec/engine/FORGE-28/SPEC.md#backends).

## Say who may start what

Every run acts as its own workflow, `cli:<path>`, whoever started it. The policy gives for each who asks the workflows they may start. All `.yaml` files in `policy/` count together, and a change holds from the next start.

```yaml
"system:admin": ["*"]
"system:schedule:*": [greet.yaml, "nightly/*"]
"cli:sign.yaml": [greet.yaml]
```

`forge policy check cli:sign.yaml greet.yaml` tells whether a start is allowed. Paths are compared as they are written, so name a workflow the same way everywhere.

A token says who asks. A run and a service are given theirs by the daemon. For a colleague or a program, issue one with `forge token issue admin:kim` or `system:runner`. All tokens end with the daemon, and a command that exits with 6 needs a new one. Who may ask what, and the patterns, are [FORGE-17](../spec/engine/FORGE-17/SPEC.md).

## Start something at a time

```sh
forge schedule create --id tidy --workflow greet.yaml --every 1h --concurrency skip
forge schedule create --id morning --workflow greet.yaml --at 09:00 --days mon,fri --timezone Asia/Seoul --inputs '{"who": "Monday"}'
forge schedule create --workflow greet.yaml --after 30m
forge schedule list
```

A schedule asks the policy as itself, so it needs a line of its own such as the one above. Without it each fire is denied, which `forge schedule list` shows. `--concurrency skip` passes over a fire while the run before it still goes. A schedule stays through restarts until you delete it. Triggers and fires are [FORGE-23](../spec/engine/FORGE-23/SPEC.md).

## Watch what runs

`forge workflow dispatch` waits for the answer, and interrupting it cancels the run. With `--async` it prints the `run_id` and leaves, and with `--stream` it prints each step and what the agent says as it happens. Whoever stops reading that for long is cut off: the command exits 5, and the run goes on. `forge workflow watch <run-id>` follows a run that somebody else started, `forge workflow cancel <run-id>` ends it, and `forge workflow health` says why nothing moves. What happened before is in `log/forge.log.jsonl`.

A run that failed has `"status": "failed"` in its answer, and the command still exits with 0. A script reads `--json`. What is told of a run is [FORGE-14](../spec/engine/FORGE-14/SPEC.md).

## Run a service

The daemon starts the services that `config.toml` names and looks after them.

```toml
[service.mailbox]
command = ["forge-mailbox", "serve", "--file", "mailbox.json"]
working_directory = "state"
```

`forge reload` starts it, and `forge service status` tells how it does. With `spawn_on_send = true` in the table it does not start with the daemon but with the first thing sent to it, which waits until the service is there. Its output is in `state/services/mailbox.log`. One that ends within a minute has failed and is left alone until `forge service run mailbox`, and `forge status` says why. One that ran for longer is started again, or, with `spawn_on_send`, waits for the next thing sent, as does one that had registered and ends with 0. A program of yours becomes a service by running [`forge service register`](../spec/engine/FORGE-20/SPEC.md#registering-a-service) and speaking JSON with it over standard input and output. The keys of the table are [FORGE-26](../spec/engine/FORGE-26/SPEC.md#services-the-daemon-looks-after). [Inbox.md](Inbox.md) and [Mailbox.md](Mailbox.md) are about the two that come with Forge.

## The packages

A folder that carries workflows and services under one name is a package. A daemon finds those in `lib/forge/package/` beside the folder of the program without a configuration. Their workflows are called `<name>:<path>`, and `[package.<name>]` with `enabled = false` in `config.toml` turns one off. [Package.md](Package.md) says how to use one and how to make one of what you have.

## Keep track of a piece of work

The `job` service keeps records of work that several runs and people write on. [Job.md](Job.md) says how to run it and how to work from a job.

## Commands

| command | what it does | spec |
|---|---|---|
| `forge serve` | runs the daemon | [FORGE-28](../spec/engine/FORGE-28/SPEC.md) |
| `forge status`, `forge reload` | shows the daemon, what is missing and its values, reads `config.toml` again | [FORGE-28](../spec/engine/FORGE-28/SPEC.md) |
| `forge workflow check`, `describe` | reads a file as the daemon does, shows its inputs | [FORGE-20](../spec/engine/FORGE-20/SPEC.md#checking-a-file), [FORGE-2](../spec/engine/FORGE-2/SPEC.md#describing-one) |
| `forge workflow dispatch` | starts a workflow | [FORGE-2](../spec/engine/FORGE-2/SPEC.md#starting-one) |
| `forge workflow active`, `watch`, `cancel`, `health` | follows runs and ends them | [FORGE-14](../spec/engine/FORGE-14/SPEC.md) |
| `forge session list`, `show`, `delete` | looks after named conversations | [FORGE-21](../spec/engine/FORGE-21/SPEC.md#reading-and-dropping-what-is-kept) |
| `forge session hold <name> -- <command>` | keeps runs out of a conversation while you are in it | [FORGE-21](../spec/engine/FORGE-21/SPEC.md#reading-and-dropping-what-is-kept) |
| `forge schedule create`, `list`, `disable`, `delete` | starts workflows at a time | [FORGE-23](../spec/engine/FORGE-23/SPEC.md) |
| `forge service status`, `run`, `restart`, `send` | looks after services and speaks to them | [FORGE-26](../spec/engine/FORGE-26/SPEC.md) |
| `forge policy check`, `forge token issue` | asks the policy, makes a token | [FORGE-17](../spec/engine/FORGE-17/SPEC.md) |
| `forge resource list`, `read` | shows the files of the working directory | [FORGE-16](../spec/engine/FORGE-16/SPEC.md#the-files-of-the-working-directory) |
