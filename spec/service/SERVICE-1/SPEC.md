# SERVICE-1: What comes with Forge

Status: accepted
Release: 0.14.0

## Summary

Two services are built with Forge and carry its version: the [inbox](../SERVICE-3/SPEC.md), which holds the questions programs ask a person, and the [mailbox](../SERVICE-2/SPEC.md), which holds the letters agents leave each other. Beside them stand workflows and policies to copy into an instance. This spec says what belongs there and what the services do alike.

## Motivation

Two things every composition of agents comes to need are a way to ask a person and a way for one agent to tell another something. Neither can be a workflow, since a run ends and what it held is gone. Neither is the engine's, which knows nothing of questions or letters ([FORGE-1](../../engine/FORGE-1/SPEC.md#when-a-capability-is-a-verb)). If each user wrote a service of their own, a screen for one instance could not show the questions of another.

## Rules

### What belongs here

A service comes with Forge where both hold:

- it works on what Forge knows of a call, which is its run, that run's root and its origin;
- it means the same on every instance.

One that needs an account, or a product of someone else's, does not.

### Beside the engine

- The engine does not know the services. A service is declared in the instance's configuration, registers as any program's does, and reaches Forge through its command line alone.
- A service does not know another.
- A service holds and hands over. It wakes no one, starts no run and does not read what it holds. When to ask, whom to wake and what an agent is told is a workflow's.

### Two services

The inbox and the mailbox both keep something for whoever comes for it, and they are two because what they keep has not the same weight. An answer in the inbox was given from outside every run, and an agent may be let act on it. A letter was written by a program, and gives no permission, whatever it says. In one box, whoever reads would have to tell the two apart each time.

### A request

A payload is an object of one key, the kind, which holds its parameters: `{"list": {}}`. A kind or a parameter the service does not know, and a request it cannot carry out, is refused: the `send` fails with `service_failed`, and the message says why. `forge service describe` prints what the service takes.

### What is kept

A service keeps everything in one file.

- A change is in the file before anyone hears of it. The file is replaced whole, so a crash leaves the one before or the one after.
- Where the file cannot be written, the service stops.
- Where the file does not read, the service does not start and leaves it as it is.
- One process keeps a file. A second that is to keep the same says so and ends.

### What is there to copy

The workflows and the policies that come with Forge are copied into an instance, and are the instance's from then on. The engine reads none of them from the repository and knows none of their paths.

## Interactions

What a service is to the daemon, how it registers, is restarted and is answered for, is the engine's.

## Alternatives considered

- **One service for both.** Every letter would carry whether it is a question, who may answer it and whether what it says may be acted on. What the two do alike is one module of the code and takes no common contract.
- **The services inside the daemon.** A change to how questions are kept would then be a change to the engine, and an instance that asks no one would hold them all the same.

## Notes
