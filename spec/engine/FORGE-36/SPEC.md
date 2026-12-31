# FORGE-36: The command line

Status: accepted
Supersedes: FORGE-30
Release: 0.21.0

## Summary

`forge` is a daemon and the client of one in a single program. This spec gives its commands and the method each calls, and what is common to them: how a daemon and a token are named, what is written where, and what the exit status says.

## Motivation

A shell script, a step of a workflow and a person at a terminal all start work with a command, and two of the three cannot look at the words it prints. A script has to tell a daemon that was not there from a token that has expired and from a run that did its work badly. Were each command to decide this for itself, every script would hold a table of them.

## Rules

### A command

A command is `forge`, its words, its arguments and its options, in the table [below](#the-commands). A command that calls a method takes these beside its own, after its words:

| option | |
|---|---|
| `--instance <name>` | [the instance to ask](../FORGE-28/SPEC.md#finding-the-daemon) |
| `--token <token>` | the [token](../FORGE-29/SPEC.md) to speak with, or else the one in `FORGE_ACCESS_TOKEN`. With neither, it asks [without a token](../FORGE-29/SPEC.md#without-a-token) |
| `--json` | the answer as JSON, on every command that does not write lines of JSON as it is |

A command sends what it was given and decides nothing about it. What a method refuses, its command is refused. A command never makes a token. Where the one it would speak with is empty, it is not taken for one left out: the command asks nothing. `status` speaks with none and looks for none.

### What it writes

| where | what |
|---|---|
| standard output with `--json` | the `result` of the method, one line of JSON |
| standard output without it | the same for a reader |
| standard error | why the command failed, and what it has to say beside its answer |

A command that failed for a refusal names the [`type`](../FORGE-19/SPEC.md#errors) of it beside the message, and writes no answer. Where a list leaves out a file that did not load, the command names the file on standard error, and with `--json` in the answer instead. The same holds of `resource read` where it writes less than the file holds.

The text for a reader is not held to a form: its words, its order and its columns change as they read better. A program reads `--json` and the exit status.

### How it exits

| status | |
|---|---|
| 0 | what was asked was done |
| 1 | the command itself came to a no: `serve` did not start, `service register` was not registered or lost the daemon, `policy check` found the start denied, `workflow check` found a file that is no workflow, `status --wait` found the daemon not ready. The first two are 1 whatever the reason, once there is a request to make |
| 4 | the request could not be made: an empty token, an option whose text is not the JSON it takes, two options that exclude each other, a name or a path that leads to no socket |
| 5 | the request was refused, no daemon answered it to the end, or `service describe` found no service of the name |
| 6 | the token was refused, with `TokenRejected` |
| 64 | the words, arguments or options are not those of a command |

The status is of the request and not of the work it started. A run that fails was started as asked, so `workflow dispatch` exits 0, and the failure is in the answer. `session hold` with a command and `hook` exit as what they stand for does.

### The commands

| command | method |
|---|---|
| `workflow dispatch [<path>] [--spec <json>] [--inputs <json>] [--parameters <json>] [--correlator <text>] [--origin <json>] [--root-id <id>] [--parent-id <id>] [--async]` | [`workflow.dispatch`](../FORGE-2/SPEC.md#starting-one) |
| the same with `--stream` for `--async` | [`workflow.dispatch_stream`](../FORGE-14/SPEC.md#following-one-from-its-start) |
| `workflow describe <path>` | [`workflow.describe`](../FORGE-2/SPEC.md#describing-one) |
| `workflow active` | [`workflow.list_active`](../FORGE-14/SPEC.md#the-active-runs) |
| `workflow watch [<run-id>]` | [`workflow.watch`](../FORGE-14/SPEC.md#following-runs) |
| `workflow health` | [`workflow.health`](../FORGE-14/SPEC.md#how-full-the-daemon-is) |
| `workflow cancel <run-id>` | [`workflow.cancel`](../FORGE-14/SPEC.md#cancelling) |
| `workflow check <file>...` | none |
| `resource list`, `resource read <path> [--max-bytes <count>]` | [`resource.*`](../FORGE-16/SPEC.md) |
| `session list`, `session show <name>`, `session delete <name>`, `session hold <name> [-- <command>...]` | [`session.*`](../FORGE-35/SPEC.md) |
| `provider status [<name>]` | [`provider.status`](../FORGE-32/SPEC.md) |
| `hook` | [`hook.call`](../FORGE-33/SPEC.md) |
| `service list`, `service describe <name>` | [`service.list`](../FORGE-26/SPEC.md) |
| `service send <name> --payload <json> [--async]` | [`service.send`](../FORGE-26/SPEC.md) |
| `service register <name> [--schema <json>]` | [`service.register`, `service.ack`](../FORGE-26/SPEC.md) |
| `service run <name>`, `service shutdown <name>`, `service restart <name>`, `service status` | [the method of the same name](../FORGE-26/SPEC.md) |
| `token issue <principal>` | [`token.issue`](../FORGE-29/SPEC.md) |
| `policy list`, `policy check <principal> <path>` | [`policy.*`](../FORGE-29/SPEC.md) |
| `schedule list`, `schedule delete <id>` | [`schedule.*`](../FORGE-31/SPEC.md) |
| `schedule create (--workflow <path> \| --spec <json>) (--every <duration> \| --after <duration> \| --at <HH:mm> --timezone <zone> [--days <days>] \| --once <time> --timezone <zone>) [--id <id>] [--inputs <json>] [--concurrency <name>]` | [`schedule.create`](../FORGE-31/SPEC.md) |
| `schedule update <id> [--every <duration> \| --after <duration> \| --at <HH:mm> --timezone <zone> [--days <days>] \| --once <time> --timezone <zone>] [--inputs <json>] [--concurrency <name>]` | [`schedule.update`](../FORGE-31/SPEC.md) |
| `schedule enable <id>`, `schedule disable <id>` | [`schedule.set_enabled`](../FORGE-31/SPEC.md) |
| `status [--wait]` | [`daemon.status`](../FORGE-28/SPEC.md#what-the-daemon-tells-of-itself) |
| `reload` | [`daemon.reload`](../FORGE-28/SPEC.md#reading-it-again) |
| `serve [--instance <name>] [--config <file>]` | none: it is [the daemon](../FORGE-28/SPEC.md#starting-and-ending) |

An option is spelled with `-` where its field has `_`. `<json>` is one text of JSON, and `<days>` the days with a comma between them.

`forge --version` writes the version of the program, and `--help`, after any command, and `forge` alone how it is used. They ask no daemon and exit 0. `hook` is internal: `forge --help` and `forge` alone leave it out of the list of commands, while `forge hook --help` still writes how it is used.

### Commands that stay

`workflow dispatch --stream` and `workflow watch` write each line of the stream as it comes, the answer first. The first exits 0 with the result of the run. The second exits 0 as the run it was given has ended, or at once where the daemon does not know it or it had ended, and goes on until it is stopped where it was given none. Either exits 5 where the connection closes before that.

### Registering a service

`service register` stands between a program and the daemon, and the program speaks with it in lines of JSON.

| where | what |
|---|---|
| standard output | each line the [service is handed](../FORGE-26/SPEC.md#a-message), as it comes. The answer to the registration is not among them |
| standard input | the answers, each the `message_id` and either `result` or `error`, as [`service.ack`](../FORGE-26/SPEC.md#answering) takes them |
| standard error | that it is registered, each answer that is passed over or refused, and what it ends for |

It registers once. It exits 0 as its input has ended and the daemon has answered each `service.ack`, and 1 where it is not registered or the connection closes before that. Once its input has ended, or nothing can read its output any more, it has 10 seconds left for that, and exits 1 after them.

### Checking a file

`workflow check` reads files as the daemon reads a workflow, and asks no daemon. It writes a line for each, in the order they were given, that names the file and says whether it is a [workflow](../FORGE-2/SPEC.md#the-file), and why where it is none. It exits 1 where one is none, or cannot be read. A string of a workflow that holds `${` is told of on standard error, and the file is a workflow all the same.

**Note.** A string is a literal, so `${` in one is most often a reference that will not be read. A command that needs a variable of the shell can write it without the braces.

### Waiting for the daemon

`status --wait` asks until the [`state`](../FORGE-28/SPEC.md#how-the-daemon-stands) is no longer `starting`, and writes that answer. It exits 0 where the state is `ready` and 1 where it is any other. It waits up to 10 seconds for a daemon to answer, and exits 5 where none does, or at once where one that had answered no longer does.

### Where there is no daemon

`status` without a daemon to answer exits 5, and says whether [the record of one](../FORGE-28/SPEC.md#what-the-daemon-tells-of-itself) is left, with its `pid` and when it started.

## Interactions

What a method takes and answers is in the spec the table links. An option has the name of the field it fills, so what the spec says of the field holds of the option.

## Alternatives considered

- **A status that says how the run went.** A script could not tell a run that failed from a daemon that was not there without reading the answer after all.
- **JSON where the output is no terminal.** A command would write one thing where it is tried and another where it is used.
- **A type of failure for each status.** There are more types than statuses a shell can hold apart, and each new one would need another.
- **An empty token taken as none.** A script that failed to read a token would hand over an empty one, and would ask as whoever runs the instance.

## Notes

**Note.** That either command that stays exits 5 as its connection closes is held by no case, since a command that is kept open does not tell how it ended.
