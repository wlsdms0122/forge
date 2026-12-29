# FORGE-1: What Forge is

Status: accepted
Release: 0.14.0

## Summary

Forge is an engine. It runs workflows, lends them the verbs that reach the world, and keeps what has to outlive a run. What a workflow is for, and what is made of several, is not its to know. This spec says what is Forge's to decide, so that where a new capability belongs is read off its role.

## Motivation

Whoever builds on Forge asks it for what they miss: a verb that makes a picture, a setting that gives an agent a character, a way for an agent to wake up. Each could be put into the daemon, and each would then be decided for everyone, in a program that has to be built and released again to change it. If the engine held what an agent is, there would be one kind of agent.

An engine that holds too little fails as well. Two workflows that speak to one conversation in turn, or a schedule that has to be there after a restart, cannot be made of commands alone.

## Rules

### What is Forge's

- a run: reading and building a workflow, carrying it out, ending it, and telling of it;
- the verbs, by which a run reaches what is outside it;
- what outlives a run: named sessions, schedules and the records of services;
- who may start what.

### When a capability is a verb

What a capability is, is the first row it meets.

| the capability | what it is |
|---|---|
| gives and takes with the run while it goes, as the hooks of an agent's turn do | a verb |
| holds what the daemon itself keeps past the run, as a conversation is | a verb |
| is known to the daemon alone, as which run this is and where its files are | a verb |
| reads the answer of a verb | a verb |
| holds something between two askings, or after the one who asked is gone | a service, which `send` reaches |
| is handed something, answers and ends, however long it takes | a command, which `shell` runs |

Whether a language model is behind the capability decides nothing. A program that makes an image is a command.

**Note.** A run ends with its daemon, and so does the command it waits for. Work that has to outlast a restart, as what another machine makes under a number it gave, is held by a service that keeps the number.

### Backends

Forge works above the programs that run an agent, its backends. What a verb means is Forge's and is the same on each. How it is done is the backend's.

- Where a backend has no means of its own for it, Forge does it in the backend's place where it can, and refuses where it cannot. Nothing a workflow asked for is dropped in silence.
- Where the meaning itself differs from one user to another, Forge holds a name, and the instance's configuration says what the name is in each backend's words. `permission` is one.
- A word is Forge's where it means the same on every backend and Forge can keep it to that meaning, as `compact` is. Whatever else a backend can do is asked of it in its own words, in a prompt or in the configuration. Forge hands those over as they are, and neither takes them apart nor knows which there are.
- What an agent does inside, which tools it has and how it is given them, is the backend's. Forge knows a tool only as an event of a session.

### What a model is told

Forge writes no text of its own into a conversation. Where a text came from, who wrote it and of what kind it is are facts, handed on as values, and the backend gives them the shape its model reads. What is said in words comes from a workflow or from the configuration, where whoever runs the instance can change it.

The prompt by which Forge compacts a conversation is the one text it cannot do without. It ships as a file, and the configuration may name another in its place.

**Note.** One sentence does not keep to this yet. An OpenAI-compatible backend is sent what `tool_end` returned as a `user` message, and Forge opens it by saying that the user did not write it.

### What is above

An agent that wakes by itself, judges, asks a person and remembers is made of a schedule, a named session, handlers and services. The engine has no such thing: no verb, method, field or setting of it names an agent as more than the session it speaks through. The same holds of whatever else is made of workflows.

What ships beside the engine is above it too. It uses what every user of Forge has, and nothing else.

## Interactions

## Alternatives considered

- **A verb for each kind of model**, such as one that makes images or speech. Each would bring its own parameters, files and formats into the grammar, and a command already gives a run all of it.
- **An agent as a part of the engine**, with a character, a memory and a time to wake. Each of these is a choice, and whoever wants another would have to change the daemon.
- **The union, or the intersection, of what the backends offer.** With the first a workflow means something else on each backend. With the second the least of them decides what a workflow may ask.

## Notes
