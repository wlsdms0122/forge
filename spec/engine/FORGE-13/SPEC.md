# FORGE-13: The protocol

Status: accepted
Superseded-By: FORGE-19
Release: 0.15.0

## Summary

Whoever uses a daemon speaks to it in lines of JSON over its socket: a request names a method, and an answer carries its result or an error. This spec gives the form of each, says how a stream and several requests share a connection, and names the errors that belong to no method. Its table of the methods says which spec each is in.

## Motivation

The command line, a service and a program of somebody's own all call one daemon, and each is written without the others. If a request whose field has the wrong type were carried out with the field left out, a caller that asked to start a run with inputs would be told of a run that had none. If a program had to read the words of a message to tell one refusal from another, a better message would break it.

## Rules

### Lines

A client connects to [the socket of the instance](../FORGE-12/SPEC.md#finding-the-daemon). Each side writes one JSON object per line, in UTF-8, and a line ends with a line feed.

A request:

| field | |
|---|---|
| `id` | a string that is not empty, of the client's choosing |
| `method` | the name of a method |
| `params` | an object of the fields of the method, none where left out |

An answer has the `id` of its request and one field beside it: `result`, an object, or `error`.

A line that is no request is answered with a `ProtocolError`, under its `id` where it has one and under null otherwise. The connection goes on.

### Fields

The fields of a method are what its spec gives and `token`, the [token](../FORGE-9/SPEC.md) the caller speaks with. `params` is an object, and left out or null it has no fields. A field that is null is one that is left out. A field the method needs that is left out, and one of another type than it takes, refuse the request with `ProtocolError`, before the method does anything. So do `params` that are no object. A field the method does not have, and one the request does not, is passed over.

### Texts and moments

A moment is a text in ISO 8601, in UTC and with a `Z`, to the second or to a fraction of it: `2026-01-31T09:00:00Z`, `2026-01-31T09:00:00.250Z`. A table that gives one as a number says so. A character is an extended grapheme cluster of Unicode, which is what a reader sees as one. JSON whose characters are counted is written as [FORGE-3](../FORGE-3/SPEC.md#what-a-value-becomes) writes it.

### Several requests

A connection takes any number of requests, and does not wait with the next until one is answered. An answer comes as it is ready, and its `id` says whose it is.

Closing a connection gives up the requests that wait on it. A client that ends its own side alone and still reads is given its answers. What that means for the work is said where the method is.

### Streams

A method that streams is answered as any other is, and lines follow its answer for as long as its spec says. Such a line has a `kind` and no `id`. A refusal is an answer, and nothing follows it. The end of a stream leaves the connection open, except where the spec of the method says that it closes.

**Note.** A line of a stream does not say which request it follows, so two streams on one connection cannot be told apart by it. A client opens a connection for each.

### Errors

An `error` is an object:

| field | |
|---|---|
| `type` | what failed, a name a program can tell it by |
| `message` | the same for whoever reads it |

A type may have fields of its own beside these, which its spec gives. The `error` of a failed run has the same form.

The type of a refusal is said by the spec whose rule refuses. These belong to none:

| `type` | what was refused |
|---|---|
| `ProtocolError` | a line that is no request, or fields that are not the method's. A spec gives the same type to what a request names wrongly, such as an identifier that is taken |
| `UnknownMethod` | a method the daemon does not have, whether or not a token is there |
| `InternalError` | nothing: the daemon met a failure that neither Forge nor the language names |

### Methods

| method | streams | where it is |
|---|---|---|
| `workflow.dispatch`, `workflow.describe` | | [FORGE-2](../FORGE-2/SPEC.md#starting-one) |
| `workflow.dispatch_stream`, `workflow.watch` | yes | [FORGE-14](../FORGE-14/SPEC.md) |
| `workflow.list_active`, `workflow.health`, `workflow.cancel` | | [FORGE-14](../FORGE-14/SPEC.md) |
| `resource.list`, `resource.read` | | [FORGE-4](../FORGE-4/SPEC.md) |
| `session.list`, `session.show`, `session.delete` | | [FORGE-5](../FORGE-5/SPEC.md) |
| `session.hold` | yes | [FORGE-5](../FORGE-5/SPEC.md) |
| `hook.call` | | [FORGE-6](../FORGE-6/SPEC.md) |
| `service.register` | yes | [FORGE-8](../FORGE-8/SPEC.md) |
| `service.send`, `service.list`, `service.ack`, `service.run`, `service.shutdown`, `service.restart`, `service.status` | | [FORGE-8](../FORGE-8/SPEC.md) |
| `token.issue`, `policy.list`, `policy.check` | | [FORGE-9](../FORGE-9/SPEC.md) |
| `schedule.list`, `schedule.create`, `schedule.set_enabled`, `schedule.delete` | | [FORGE-10](../FORGE-10/SPEC.md) |
| `job.create`, `job.show`, `job.list`, `job.update`, `job.delete` | | [FORGE-11](../FORGE-11/SPEC.md) |
| `daemon.status`, `daemon.reload` | | [FORGE-12](../FORGE-12/SPEC.md) |

## Interactions

A run that fails is no error of the request that started it ([FORGE-2](../FORGE-2/SPEC.md#starting-one)). The [command line](../FORGE-15/SPEC.md) is one client of this protocol.

## Alternatives considered

- **Refusing a field the method does not have.** It would find a name that is misspelled, and a daemon would refuse every client newer than itself for a field it could do without.
- **Answering in the order the requests came.** A run that takes an hour would hold back every answer behind it.
- **A number for each error**, as JSON-RPC has. A name says what it is where it is read, and needs no table to look it up in.

## Notes

**Note.** `InternalError` is held by no case, since no request is known to cause it, and neither is a client that ends its own side alone, since a case closes both. The table of methods is held by the cases of the specs it names.
