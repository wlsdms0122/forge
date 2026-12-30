# FORGE-17: Who asks and what they may do

Status: accepted
Supersedes: FORGE-9
Superseded-By: FORGE-29
Release: 0.16.0

## Summary

Every request to the daemon is spoken with a token, and the token says who asks. This spec says what a token is, who is given which, what each may ask, and how the policy decides which workflow whom may start.

## Motivation

A workflow runs commands and agents, and what they are told to do comes from outside: a page an agent read, a message somebody sent. Each reaches the same socket as whoever runs the instance. Were they told apart by the user of the system they run as, there would be nothing to tell apart. So what a run starts carries a token of its own, which can do what the workflow is granted and cannot make itself another.

## Rules

### A token

A token is a text the daemon makes, and it names one principal and has an `id`: for the token of a run the `run_id`, and otherwise one no other token has. A request carries it as `token` among its [fields](../FORGE-19/SPEC.md#fields). Whoever holds it is that principal: nothing else of the caller is asked.

- `daemon.status` asks for no token. Every other method refuses a request without one, an empty one among them, with `ProtocolError`.
- A token the daemon did not make is refused with `TokenRejected`.
- A token holds until the daemon that made it ends. The daemon that starts after it refuses it with `TokenRejected`.
- The token of a run starts work until the run ends. From then on `workflow.dispatch`, `workflow.dispatch_stream`, `service.send`, `schedule.create`, `schedule.set_enabled`, `schedule.delete`, and `workflow.cancel` refuse it with `TokenRejected`. Every other method takes it as before.

A token is refused for what it is before a method looks at who holds it or at what else was asked.

**Note.** A token is not kept on disk, so a daemon that starts again gives new ones to what it starts, and whoever held one of the old has to be given another.

### Principals

| principal | who it is | who gives its token |
|---|---|---|
| `cli:<path>` | a run of the workflow at the [path](../FORGE-2/SPEC.md#the-path), `<inline>` among them, and every process the run starts | the daemon, to the run as it starts |
| `service:<name>` | the [service of that name](../FORGE-26/SPEC.md#services-the-daemon-looks-after) that the daemon looks after | the daemon, each time it starts the service |
| `system:schedule:<id>` | a [schedule](../FORGE-23/SPEC.md) as it fires | nobody: the daemon alone acts as it |
| `system:runner` | a program that runs workflows for others | an admin |
| `system:admin` | whoever runs the instance | the daemon, to whoever starts it, and an admin |
| `admin:<user>` | one of several who run it | an admin |

`system:admin` and every `admin:<user>` are admins. A `<user>` is one or more of the ASCII letters and digits, `_`, `.` and `-`.

A run is `cli:<path>` whoever started it. So whoever may start a workflow may have done whatever that workflow may do, and a run that starts another does not lend it what it may do itself.

### Being given one

`token.issue` answers a new token.

| field | |
|---|---|
| `principal` | `system:runner`, `system:admin` or `admin:<user>` |

The answer has the `token`, its `id` and the `principal`. Any other principal is refused with `ProtocolError`, and so is a caller that is no admin, whichever it asks for.

### What each may ask

| method | a run | a service | a runner | an admin |
|---|---|---|---|---|
| `workflow.dispatch`, `workflow.dispatch_stream`, `schedule.create` | what the policy grants | what the policy grants | what the policy grants | what the policy grants |
| `workflow.cancel`, `schedule.set_enabled`, `schedule.delete` | what the policy grants | what the policy grants | what the policy grants | what the policy grants |
| `service.register`, `service.ack`, `service.run`, `service.restart`, `service.shutdown` | no | under its own name | yes | yes |
| `daemon.reload` | no | no | yes | yes |
| `token.issue` | no | no | no | yes |
| every other method | yes | yes | yes | yes |

Where the table says no, and where a service names another, the request is refused with `ProtocolError`.

**Note.** What every token may ask is not little. A run reads the schedules with their inputs and deletes sessions that others speak through. The policy says which workflows are started, and is no wall between the runs of one instance.

### The policy

The policy says which principal may start which workflow. It is asked wherever a run would start: of whoever asks for one by a request, of a run whose [`dispatch`](../FORGE-16/SPEC.md) step does, and of a schedule each time it fires. It is asked as well of whoever would hold what starts or goes: one who may start the workflow of a run that goes may cancel the run, and one who may start the workflow of a schedule may make, enable, disable and delete the schedule. Of what a run of a workflow of [a package](../FORGE-27/SPEC.md#what-it-may-start) asks for in the same package the policy is not asked.

What it does not grant is refused with `PolicyDenied`, and nothing of the workflow runs. Where it grants nothing, nothing starts that it is asked of, whoever asks. A workflow that is [no workflow](../FORGE-2/SPEC.md#the-file) is refused for that before the policy is asked.

It is written in the files under the folder of the policy whose names end in `.yaml`, those in folders inside it among them, and hidden ones not. Each is an object that gives for a pattern of principals a list of patterns of workflows, all of them texts, and any other file, an empty one among them, does not read. The files are one policy: a principal may start what any of them grants it, and nothing takes a grant back.

| pattern | what it is | what matches |
|---|---|---|
| `*` | of either | everything |
| `<text>:*` | of principals | what begins with the text and the colon |
| `<text>*` | of workflows | what begins with the text |
| any text without a `*` | of either | the same text alone |

A pattern is matched against the principal, and against the path of the workflow as it was asked for. A text with a `*` anywhere else is no pattern. It is left out and the rest of its file holds. A file that does not read grants nothing, and the others hold.

The files are read as they are each time the policy is asked.

**Note.** A file reached by a relative path and by an absolute one is two workflows to the policy. Since a policy only grants, the second spelling reaches nothing that is not granted to it.

### Asking the policy

`policy.list` answers what the daemon reads.

| field | |
|---|---|
| `policy` | an object with an entry for each pattern of principals: the patterns of workflows granted to it by all the files, each once, in the order of their text |
| `failures` | for each file that does not read and each pattern left out, the `path` of the file under the folder of the policy, the `reason`, and `mtime`, when the file was last changed |

`policy.check` answers whether a `principal` may start a `workflow`: both as they were asked, and `allowed`, `true` or `false`. It asks for the texts alone. Neither has to name anything there is, and a request without either is refused with `ProtocolError`. `forge policy check` ends with 0 where it is allowed and with 1 where it is not.

## Interactions

[FORGE-19](../FORGE-19/SPEC.md) gives the shape of a request and of a refusal, and [FORGE-28](../FORGE-28/SPEC.md) where the folder of the policy is and how a daemon hands over its first token. The principal of the caller is what a [service](../FORGE-26/SPEC.md#a-message) is told of who sent a message.

## Alternatives considered

- **Telling callers apart by the process that connects.** An agent's command and the hand of whoever runs the instance are both processes of one user, and one can be started by the other.
- **A run acting as whoever started it.** An admin who starts a workflow would lend every command and agent in it all that an admin may do.
- **A token that ends with its run for every method.** What a run leaves behind has work to finish that starts nothing: a process watches the run it dispatched. It would have to be handed another token for that.
- **A policy that also denies.** What a principal may do would depend on the order in which files are read, or on a second rule for which of two wins.

## Notes

**Note.** That a token cannot be made by guessing, and that the text of a refusal is any help, are held by no case.
