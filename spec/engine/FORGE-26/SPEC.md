# FORGE-26: Services

Status: accepted
Supersedes: FORGE-8
Release: 0.19.0

## Summary

A service is a program that stands beside the daemon and answers what is sent to it by name. This spec says how a program registers as one, what it is handed and how it answers, how a run or a client sends to it, how the daemon looks after the services that the configuration names, and how what is sent to one of those waits for it, or starts it.

## Motivation

A command does its work and ends, so it cannot hold a line to a chat, or a question that is answered tomorrow. A program that can has to be found by the workflows that need it, and has to know which of them asks. Without the daemon between them each workflow would carry an address, a protocol and a way to say who it is for every such program, and a run that was cancelled would leave it working for nobody.

A program takes a moment to start, and what is sent in that moment has nobody to go to. Whoever sends as the daemon starts would be refused although the service is about to be there, and would have to ask for its status, and ask again, until it is. The daemon knows which services are on their way, as it is the one that starts them. It can leave one out until something is sent to it as well: a program that is seldom needed would otherwise run in every instance that names it.

## Rules

### Registering

`service.register` makes the connection it is asked on the service of a name.

| field | |
|---|---|
| `service` | the name, a text that is not empty |
| `schema` | an object that says what the service takes, for whoever would send to it. Left out where there is nothing to say |

It is answered with `registered`, `true`, and the `service`, and from then on the connection is handed messages. Whoever has seen the answer can send to the name. Forge reads nothing in the `schema`.

A name has one service. The last to register has it, and the daemon closes the connection of the one before. A connection may register several names. They all are free as it closes, and one that registers a name it has already is itself the one before.

`service.list` answers the `services` that are registered, in the order of their names: the `service` of each, and its `schema` where it gave one.

### A message

What is sent to a service comes to its connection as an object.

| field | |
|---|---|
| `kind` | `service.message`. A service passes over a kind it does not know |
| `service` | the name |
| `message_id` | the id of the message, no other's |
| `envelope` | who sent it |
| `payload` | what was sent, an object, as it was given |

The `envelope` is Forge's to say, and not the sender's:

| field | |
|---|---|
| `principal` | the [principal](../FORGE-29/SPEC.md#principals) that sent it |
| `run_id` | the run it was sent from, empty where it was sent from none |
| `origin`, `correlator` | those the run was [started with](../FORGE-14/SPEC.md#what-a-caller-says-of-a-run). Where there is no run, `{"kind": "rpc"}` and none |
| `root_id`, `id` | the root of the run's tree and the node the run is, left out where there is no run |

A message is a run's where a step of the run sends it and where a process does with the token of the run.

### Answering

`service.ack` answers a message.

| field | |
|---|---|
| `service` | the name |
| `message_id` | the id of the message |
| `result` | the answer, an object |
| `error` | in place of `result`, an object whose `message` says what failed |

With neither, the answer is an empty object. It is answered with `ok`, `true`, whether or not somebody still waits for the message.

An ack reaches only a message that was handed to the `service` it names. Both fields together, one that is no object, and an `error` without a `message` that is a text are refused with `ProtocolError`, and whoever waits is told that the service failed.

### Sending

A run sends with `send`:

`send(service: String, payload: Dictionary<String, Any>, timeout: Double?) -> Any`

A `payload` left out is empty. `send` returns the `result` of the service, and holds no [slot](../FORGE-3/SPEC.md#steps-and-slots) while it waits. A request sends with `service.send`:

| field | |
|---|---|
| `service` | the name |
| `payload` | an object, empty where left out |
| `async` | `true` to wait for no answer, `false` where left out |

Its answer is the `result` of the service. With `async` it is the `service`, the `message_id` and the `status` `dispatched`, once the message is handed on, and what [waits](#waiting-for-a-service) is not handed on yet. A [`timeout`](../FORGE-3/SPEC.md#a-timeout) is as it is everywhere.

| what comes | `type`, of a refused request and of a failed run | a `catch` reads |
|---|---|---|
| no service of the name is registered, and it is not [waited for](#waiting-for-a-service) or does not come | `ServiceUnavailable` | `service_unavailable` |
| the service leaves before it answers | `ServiceUnavailable` | `service_unavailable` |
| the service answers with an `error` | `ServiceFailed`, with the `message` of the error | `service_failed` |
| the service answers with what is refused | `ServiceFailed` | `service_failed` |
| `timeout` seconds pass | `timeout`, of a run alone | `timeout` |

A message is handed to one service, once. Where the service leaves, the message is not kept for the next.

### Waiting for a service

What is sent to a name under which no service is registered waits for one where the daemon is to have the [service of that name](#services-the-daemon-looks-after) running:

| the service of the name | what is sent to it |
|---|---|
| is started or restarted, or is to start with a daemon that is still starting | waits |
| is `waiting`, and the daemon is not ending | starts it, and waits |
| is neither: it is `stopped` or `failed`, the configuration gives none, or it does not run and the daemon is ending | is refused with `ServiceUnavailable` |

- It is handed on as soon as a service of the name registers, whoever registers it.
- It waits 10 seconds at most, and is then refused with `ServiceUnavailable`. A `timeout` counts the wait in.
- Each of these holds of what already waits as well: a service that comes to be `waiting` meanwhile is started, and where the last comes to be so, what waits is refused at once.
- What is sent while a service starts waits for that start and makes no other.
- Where whoever sent it [is gone](#a-message-nobody-waits-for) before a service registers, it is handed to nobody, one sent with `async` as well. A service it started runs on.

### A message nobody waits for

Where whoever waits for an answer is gone before it comes, because its run ended, its `timeout` passed or its connection closed, the service is told once, after the message: an object with the `kind` `service.message_cancelled`, the `service` and the `message_id`. Of a message sent with `async` it is told nothing.

**Note.** Whether to stop the work is the service's to decide. An answer it gives after that is taken and dropped.

### Services the daemon looks after

A `[service.<name>]` table of the [configuration](../FORGE-28/SPEC.md#the-configuration) names a program that the daemon starts and looks after. The `<name>` is written as [that of an instance](../FORGE-28/SPEC.md#the-instance-and-its-home), and any other refuses the file with `ConfigError`. The program is a service as any other once it registers. [A package](../FORGE-27/SPEC.md#its-services) declares one as the configuration does, and what is said here of a service the configuration gives is said of that one too.

| key | takes | default |
|---|---|---|
| `command` | the program and its arguments, an array of strings | none, and a table without it is [skipped](../FORGE-28/SPEC.md#backends) |
| `working_directory` | a path | the folder the daemon was started in |
| `environment` | a table of strings, variables beside those of [a child of the daemon](../FORGE-28/SPEC.md#the-variables-a-child-is-given), which hold where both write one | none |
| `auto_spawn` | a bool | `true`, and `false` where `spawn_on_send` is `true` |
| `spawn_on_send` | a bool | `false` |
| `log_file` | a path | `state/services/<name>.log` in the home |

A program written as a relative path that holds a `/` is under the folder of the file.

- It is started as the daemon starts where `auto_spawn` is on, by what is [sent to it](#waiting-for-a-service) where `spawn_on_send` is, and otherwise as it is asked for. A reload takes these two keys from the file whether or not the service runs, and starts none that was there before.
- One that was shut down, whether or not it ran, is `stopped`, and is started by nothing that is sent to it, until it is asked for or the daemon starts again. Nor does what is sent start one that is `failed`, until then.
- It is started with the token of `service:<name>` and the variables of [a child of the daemon](../FORGE-28/SPEC.md#the-variables-a-child-is-given), and both of its outputs are added to its log.
- One that does not end when it is asked to is killed.
- It ends with the daemon. A daemon that starts and finds one left by the daemon before ends it first.

What becomes of one that could not be started, or that ends without having been asked to, is what the first of these that fits says:

| how it ended | with `spawn_on_send` | without |
|---|---|---|
| it could not be started | `failed` | `failed` |
| at no time since it was started was a service of its name registered | `failed` | as the rows below say |
| it ran for a minute or more | `waiting` | it is started again at once |
| its exit code was 0 | `waiting` | `failed` |
| in any other way | `failed` | `failed` |

**Note.** A service with `spawn_on_send` that has nothing left to do may end with 0 whenever it likes: what is sent once it is no longer registered starts it.

`service.run` starts the service of a `name` where it does not run, `service.shutdown` ends it, and `service.restart` ends it and starts it. Each is answered with the status the service then has. A `name` the configuration does not give is refused with `ProtocolError`, whether or not somebody registered it.

`service.status` answers the status of every one of the `services` the configuration gives, in the order of their names.

| field | |
|---|---|
| `name` | the name |
| `state` | `running`, `waiting` where what is sent to it starts it, `failed` where it ended or could not be started and is not started again, or `stopped` where it does not run for any other reason |
| `auto_spawn` | whether it starts with the daemon |
| `pid`, `started_at` | its process and when that began, while it runs |
| `last_exit_code` | what its process last ended with, where it has ended since it was last asked for |
| `reason` | why it is not there though it is to be, a text: it is `failed`, or it has `spawn_on_send` and has run for 10 seconds or more, and in the last 10 no service of its name was registered |
| `log_file` | the path of its log, where there is a `reason` and the log was written in since the program was started |
| `registered` | whether a service of the name is registered. `service.status` alone says it |

## Interactions

[FORGE-29](../FORGE-29/SPEC.md#what-each-may-ask) says who may register, answer and control a service. Whoever may send starts one that has `spawn_on_send`: the configuration allows that, and `service.run` is not asked. [FORGE-1](../FORGE-1/SPEC.md#when-a-capability-is-a-verb) says when a capability is one.

## Alternatives considered

- **Keeping a message for the next service of the name.** A service that ended halfway would be handed what it may already have done. What waits for a service to register was handed to nobody.
- **Waiting without an end.** A program that runs and never registers would hold whoever sends to it, and nothing would say why.
- **Having the sender try again.** Every workflow would carry the loop, and would have to tell a service that is on its way from one that is not.
- **Starting a program again and again until it stays.** What ended as it started ends so again until something is mended, and whoever could mend it hears of it only once the trying is over. Trying a few times first would put that off.
- **Starting every service by what is sent to it.** A program may have work of its own that nothing sent begins, as one that listens to a chat does.
- **Starting a service that was shut down or has failed.** Whoever ended it would have it back with the next message, and one that cannot run would be tried again with every message.
- **Ending a service nothing is sent to any more.** The daemon cannot tell one that is done from one that still holds something.
- **Several services under one name.** Whoever sends could not say which it reached, and what one of them holds would be missing from the other.
- **Refusing a name that is taken.** A service that is started again would be kept out by the connection of the one that is on its way to end.
- **A schema Forge holds a payload to.** What a service takes is its own, and it says best itself what is wrong with it.

## Notes

**Note.** What becomes of a program that ran for a minute, that a service which does not end when asked is killed, what is sent while the daemon starts or ends, and the text of a log are held by no case, as each is a matter of time or of the program.
