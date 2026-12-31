# SERVICE-5: The name of an agent, and who wakes it

Status: accepted
Superseded-By: SERVICE-8
Release: 0.15.0

## Summary

An agent is a workflow file, and what it remembers is a named session. This spec fixes how the one is found from the other, so that whatever has something for an agent, a letter or an answer, can wake it without being told how.

## Motivation

A service holds what is meant for an agent and wakes no one ([SERVICE-1](../SERVICE-1/SPEC.md#beside-the-engine)). Someone has to open the agent's session once there is something in it to read, with the agent's own permission, folder and handlers, and those are in the workflow that opens it. Were each sender told which workflow that is, every letter and every question would carry it, and an agent that moved would no longer be reached.

## Rules

### The name

```
session = agent "/" title
agent   = the first part, the name of a file, agent/<agent>.yaml
title   = one or more parts
```

The whole is [a session's name](../../engine/FORGE-21/SPEC.md#which-session), and is in lowercase, so the file is named in lowercase too.

- A session is opened by the workflow of its agent, and by no other.
- That workflow takes `prompt`, a text, and `session`, the whole name. With an empty `prompt` it has the session hear what is kept for it, and where nothing is, it ends without a turn.
- What is kept for a session is kept under its name as Forge holds it, in lowercase: its letters under that name in the [mailbox](../SERVICE-2/SPEC.md), and its questions with that `group` in the [inbox](../SERVICE-4/SPEC.md).

**Note.** Neither the engine nor the file keeps an agent's workflow from being handed another's session. Who may start an agent's workflow is the policy's to say.

### A letter

`mailbox/tell.yaml` keeps the letter, and then starts the workflow of the reader's session with an empty `prompt`. It does not wait for it, and answers what the [mailbox](../SERVICE-2/SPEC.md) does.

| input | type | |
|---|---|---|
| `to` | `String` | the reader's session |
| `text` | `String` | the letter |
| `name` | `String?` | what the sender calls itself |
| `workflow` | `String?` | the workflow that opens the session, its agent's where left out |

A `to` that is no session's name, or of one part where no `workflow` is handed, fails the run before a letter is kept. Where the workflow cannot be started the run fails and says that the letter is kept.

### An answer

- `inbox/leave.yaml` leaves a question under a session's name and answers with its `id`.
- `inbox/wake.yaml` takes no input, answers nothing and follows the inbox for as long as it runs. For each group with an answer it has not told of, it starts the workflow of the session the group names, with an empty `prompt`. It passes over a group that names no session it may start.
- One run of it serves an instance. As it starts it tells of every answer that waits, so one that a restart ended, and that a schedule starts again, has missed none.

| input of `inbox/leave.yaml` | type | |
|---|---|---|
| `to` | `String` | the session the answer is for |
| `question` | `String` | one line |
| `body` | `String?` | what the person has to know |
| `choices` | `Array<String>` | what there is to choose from. Without any the answer is a text |

### What wakes and what is read

Waking a session carries nothing. What there is to read is in the service, and is read by whoever opens the session first. So a session that is woken twice reads once, and one that was not woken reads when it is opened for another reason.

## Interactions

Who may start whom is the instance's policy. What wakes an agent has to be let start its workflow.

## Alternatives considered

- **A run for each question, which waits for its answer.** It ends with a restart, and the question with it or without anyone to tell.
- **Whoever answers wakes the agent.** Every screen and terminal would have to, and a remembered answer has no one who gives it.

## Notes
