# SERVICE-9: What comes with Forge

Status: accepted
Supersedes: SERVICE-1
Release: 0.19.0

## Summary

Three services are built with Forge and carry its version: the [inbox](../SERVICE-4/SPEC.md), which holds the questions programs ask a person, the [mailbox](../SERVICE-2/SPEC.md), which holds the letters agents leave each other, and [job](../SERVICE-7/SPEC.md), which holds the records of work. Beside them stand the workflows made for them, in a [package](../../engine/FORGE-27/SPEC.md), and agents and policies to copy into an instance. This spec says what belongs there and what the services do alike.

## Motivation

Three things every composition of agents comes to need are a way to ask a person, a way for one agent to tell another something, and a record of work that outlives whoever does it. None can be a workflow, since a run ends and what it held is gone. None is the engine's, which knows nothing of questions, letters or jobs ([FORGE-1](../../engine/FORGE-1/SPEC.md#when-a-capability-is-a-verb)). If each user wrote a service of their own, a screen for one instance could not show the questions of another.

## Rules

### What belongs here

A service comes with Forge where both hold:

- it works on what Forge knows of a call, which is its run, that run's root and its origin;
- it means the same on every instance.

One that needs an account, or a product of someone else's, does not.

A workflow comes with Forge where others make their own of it, or have to agree with it on a name. Its spec says only what they rest on.

### Beside the engine

- The engine does not know the services. A service is declared in the instance's configuration or by a package, registers as any program's does, and reaches Forge through its command line alone.
- A service does not know another.
- A service holds and hands over. It wakes no one, starts no run and does not read what it holds. When to ask, whom to wake and what an agent is told is a workflow's.

### Two services

The inbox and the mailbox both keep something for whoever comes for it, and they are two because what they keep has not the same weight. An answer in the inbox was given from outside every run, and an agent may be let act on it. A letter was written by a program, and gives no permission, whatever it says. In one box, whoever reads would have to tell the two apart each time.

### A request

A payload is an object of one key, the kind, which holds its parameters: `{"list": {}}`. A kind or a parameter the service does not know, and a request it cannot carry out, is refused: the `send` fails with `service_failed`, and the message says why. A parameter the service knows, or a field of one, that is null is one that is left out. `forge service describe` prints what the service takes.

| what | how it is written |
|---|---|
| a time | ISO 8601 in UTC, to the second: `2026-12-25T14:10:03Z` |
| `origin`, what started the run a call came from | `{kind, id?}`, as Forge's envelope gives it |
| a field with a `?` | left out where there is nothing to say |

### Taking

What waits under a name is handed over by a `take`.

- A take is answered at once, with nothing where nothing waits.
- It gives what waits in its order, from the first, and ends before the first that would bring it past 9,300 UTF-16 units. The first is given whatever it comes to. What is counted is the JSON of each with the comma after it, characters outside ASCII as they are.
- What is given to one take is given to no other. Of two that take one name at once, one gets it.
- What was given waits no more, read or not. Where the caller leaves before the reply reaches it, what it was given waits again, each in its place among what waits. This holds for the latest 200 takes that found something, and not past a restart.
- Whoever may call the service may take under any name. A name is no secret and no lock.

**Note.** The 9,300 is for the backend that reads the least at once from the end of a tool, `claude`, which was seen to read 10,000 in version 2.1. The rest is for what a workflow says of what it hands over. A single thing that is longer is not lost on its reader: the engine tells a workflow which texts its agent did not read, and what a turn opens with has no such limit.

### What is kept

A service keeps everything in one file. `job` keeps a file for each job, and [says itself](../SERVICE-7/SPEC.md#what-is-kept) what becomes of one that does not read.

- A change is in the file before anyone hears of it. The file is replaced whole, so a crash leaves the one before or the one after.
- Where the file cannot be written, the service stops.
- Where the file does not read, the service does not start and leaves it as it is. One that an earlier version kept reads.
- One process keeps a file. A second that is to keep the same says so and ends.

### In a package

Each service comes as a package of its own name, which brings the service and, where there are any, [the workflows that speak with it](../SERVICE-11/SPEC.md). [Ember](../SERVICE-12/SPEC.md) comes as one that brings no service. They are [the packages that ship](../../engine/FORGE-27/SPEC.md#where-packages-are) and are used from where they lie, so an instance has them without having declared or copied anything, and may [turn one off](../../engine/FORGE-27/SPEC.md#turning-one-off).

- A service has both `auto_spawn` and `spawn_on_send`: it is started with the daemon, and by what is sent to it once it is [`waiting`](../../engine/FORGE-26/SPEC.md#services-the-daemon-looks-after).
- What it keeps is in the folder `FORGE_STATE` names, where it is not started with another place.

| package | workflows | what it keeps |
|---|---|---|
| `inbox` | `inbox:leave.yaml`, `inbox:wake.yaml` | `inbox.json` |
| `mailbox` | `mailbox:tell.yaml` | `mailbox.json` |
| `job` | | the directory `job` |
| `ember` | `ember:turn.yaml`, `ember:listen.yaml` | |

### What is there to copy

What is a user's own to change, an agent and the policy that says who may start it, comes to be copied into an instance, out of a package or out of the repository, and is the instance's from then on. The engine reads none of it where it is copied from and knows none of the paths.

## Interactions

What a service is to the daemon, how it registers, is restarted and is answered for, is the engine's.

## Alternatives considered

- **One service for both.** Every letter would carry whether it is a question, who may answer it and whether what it says may be acted on. What the two do alike is one module of the code and takes no common contract.
- **The services inside the daemon.** A change to how questions are kept would then be a change to the engine, and an instance that asks no one would hold them all the same.

## Notes

**Note.** That a change is in the file before anyone hears of it, and that of two takes at once one gets a thing, no case can show to hold always. The cases show what is there after a crash, and the rest is the work of tests that try many times.
