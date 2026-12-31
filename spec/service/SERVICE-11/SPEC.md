# SERVICE-11: The name of an agent, and who wakes it

Status: accepted
Supersedes: SERVICE-8
Release: 0.21.0

## Summary

An agent is a workflow file, and what it remembers is a named session. This spec fixes how the one is found from the other, so that whatever has something for an agent, a letter or an answer, can wake it without being told how.

## Motivation

A service holds what is meant for an agent and wakes no one ([SERVICE-9](../SERVICE-9/SPEC.md#beside-the-engine)). Someone has to open the agent's session once there is something in it to read, with the agent's own permission, folder and handlers, and those are in the workflow that opens it. Were each sender told which workflow that is, every letter and every question would carry it, and an agent that moved would no longer be reached.

## Rules

### The name

```
session = agent [ "/" title ]
agent   = the first part, the name of a file, agent/<agent>.yaml
title   = one or more parts
```

The whole is [a session's name](../../engine/FORGE-35/SPEC.md#which-session), and is in lowercase, so the file is named in lowercase too. A single-part name (`ember`) is the default form, and a multi-part name (`tinker/a`, `ember/home/deep`) follows the same rule: its workflow is `agent/<agent>.yaml`, where `<agent>` is its first part.

- A session is opened by the workflow of its agent, and by no other.
- That workflow takes `prompt`, a text, and `session`, the whole name. With an empty `prompt` it has the session hear what is kept for it, and where nothing is, it ends without a turn.
- What is kept for a session is kept under its name as Forge holds it, in lowercase: its letters under that name in the [mailbox](../SERVICE-2/SPEC.md), and its questions with that `group` in the [inbox](../SERVICE-4/SPEC.md).

**Note.** Neither the engine nor the file keeps an agent's workflow from being handed another's session. Who may start an agent's workflow is the policy's to say.

### A letter

`mailbox:tell.yaml` keeps the letter, and then starts the workflow of the reader's session with an empty `prompt`. It does not wait for it, and answers what the [mailbox](../SERVICE-2/SPEC.md) does.

| input | type | |
|---|---|---|
| `to` | `String` | the reader's session |
| `text` | `String` | the letter |
| `name` | `String?` | what the sender calls itself |
| `workflow` | `String?` | the workflow that opens the session, its agent's where left out |

A `to` that is no session's name fails the run before a letter is kept. Where the workflow cannot be started the run fails and says that the letter is kept.

### An answer

- `inbox:leave.yaml` leaves a question under a session's name and answers with its `id`.
- `inbox:wake.yaml` takes no input. It looks once at the answers that wait, whoever gave them and whenever, and for each group that has one it starts the workflow of the session the group names (`agent/<first part>.yaml`), with an empty `prompt`. It waits for none of them, and ends.
- Whoever answers a question that was left starts `inbox:wake.yaml` once the answer is kept.

| input of `inbox:leave.yaml` | type | |
|---|---|---|
| `to` | `String` | the session the answer is for |
| `question` | `String` | one line |
| `body` | `String?` | what the person has to know |
| `choices` | `Array<String>` | what there is to choose from. Without any the answer is a text |

`inbox:wake.yaml` answers with both of these, each in the order in which the first answer of each group came:

| field | |
|---|---|
| `woken` | the groups whose workflow was started |
| `left` | an object for each other group, of the `group` and the `reason` nothing was started for it, a text |

A group whose workflow is not there or may not be started is among the `left`. That is no failure of the run, which fails only where the inbox does not answer.

**Note.** A [group](../SERVICE-4/SPEC.md#a-question-that-is-left) need not be the name of an agent, so an answer that wakes nobody may be as it is to be. A `to` of a letter is always one, and `mailbox:tell.yaml` fails.

### The command that answers

`forge-inbox answer <id> [<choice>] [--text <text>] [--remember] [--json]` sends the `answer` to the inbox, and where the question was left it then runs `inbox:wake.yaml` and waits for it to end, for 10 seconds at most. A run that takes longer goes on.

- Its status says whether the answer is kept: 0 where it is, whatever became of the waking, and that of [`forge service send`](../../engine/FORGE-36/SPEC.md#how-it-exits) where it is not. Nobody is woken then.
- Where it does not know that somebody was woken for the group of the question, it says so on standard error, with the reason and with the command that tries again. Of any other group it says nothing.
- With `--json` it prints instead what `inbox:wake.yaml` answered, and both fields empty where the question was not left. Where the workflow did not start, failed or took longer, the group of the question is what is `left`.

### What wakes and what is read

Waking a session carries nothing. What there is to read is in the service, and is read by whoever opens the session first. So a session that is woken twice reads once, and one that was not woken reads when it is opened for another reason.

- A session that is in a turn as it is woken is opened again after it, and reads then what came in the middle of the turn.
- An answer for which nobody was woken waits for the next `inbox:wake.yaml`, whoever starts it. So does one that a [remembered answer](../SERVICE-4/SPEC.md#remembering) gave, since nobody was there to give it.

## Interactions

Who may start whom is the instance's policy. What wakes an agent has to be let start its workflow.

## Alternatives considered

- **A run for each question, which waits for its answer.** It ends with a restart, and the question with it or without anyone to tell.
- **A run that follows the inbox for as long as the daemon does.** Every instance would hold a run that never ends and a schedule to bring it back, whether or not anybody asks anything, and the inbox could never rest. It would find an answer that nobody woke for by itself, which a schedule that starts `inbox:wake.yaml` once in a while does as well.
- **The answer given by a workflow, which then wakes.** No run [settles a question](../SERVICE-4/SPEC.md#answering).
- **Whoever answers starting the agent's workflow.** Each screen would have to know how an agent is found from its name, and to be let start every agent.
- **Failing where somebody was not woken.** The answer is kept, and whoever is told of a failure gives it again and is refused.
- **Requiring a slash in every agent session name.** An agent with a single conversation had to carry an artificial suffix such as `/home`, and one rule taking the first part handles both single-part and multi-part names without special cases.

## Notes
