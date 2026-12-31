# SERVICE-12: Ember

Status: accepted
Supersedes: SERVICE-10
Release: 0.21.0

## Summary

Ember is an agent that comes with Forge. It keeps one conversation, sleeps until something wakes it, does what there is to do, and leaves to a person what only a person can decide. It is used as it is, or made into others. How an agent lives is the package's, and what makes one agent itself is a file of whoever has it.

## Motivation

The engine has no agent, and says that one is a composition ([FORGE-1](../../engine/FORGE-1/SPEC.md#what-is-above)). Whoever wants one that lives on then has to find the composition alone: that a conversation is told who it is again once it was compacted, that an answer is told in words and not shown among the choices, that a refused command is taken by a model for all of them. Each is easy to get wrong, and none of them is what the agent is for.

## Rules

### What is whose

| file | whose | what it holds |
|---|---|---|
| `agent/<name>.yaml` | the user's | the `invoke` that opens the session, with its `model`, `effort`, `permission` and `cwd`; the name of the conversation it goes on with; the `role` |
| `ember:turn.yaml` | the [package](../SERVICE-9/SPEC.md#in-a-package)'s | one waking: what the agent is told of how it lives, and what it hears |
| `ember:listen.yaml` | the package's | the part of a waking that has the letters heard |

- The package holds the first `agent/<name>.yaml`, `agent/ember.yaml` (whose default `session` is `ember`), and a policy, both [to copy](../SERVICE-9/SPEC.md#what-is-there-to-copy). The agent names the permission `ember`, which is the user's to write in the configuration. A copy of `agent/ember.yaml` under another name is another agent, with its own principal, memory, questions and letters.
- With that policy `agent/ember.yaml` may live so, leave a question and write a letter, and an answer and a letter wake every agent of the instance. What another agent may start is one more line, for its own file.
- The two workflows of the package join the session of the `invoke` that dispatches them and open none. So the policy knows each agent by its own file.

### What an agent calls

| workflow | input | type | |
|---|---|---|---|
| `ember:turn.yaml` | `session` | `String` | the name of its session |
| | `role` | `String` | who it is and what it does |
| | `prompt` | `String` | what it is asked, empty where left out |
| `ember:listen.yaml` | `to` | `String` | the name its letters are kept under |
| | `prompt` | `String` | what it is asked, empty where left out |

Each answers with what the agent said to the first thing it heard, and with an empty text where it heard nothing. [What it is told](#what-it-is-told) as its conversation begins is not a thing it hears.

An agent that leaves no questions calls `ember:listen.yaml` by itself. It hears what it is asked and its letters as [a waking](#a-waking) does, asks nothing of the inbox, hears no answers and is told no `role`.

### A waking

A waking is one run of the agent's workflow ([SERVICE-11](../SERVICE-11/SPEC.md#the-name)). It hears, in this order: the answers to what it left, what it is asked with `prompt`, and its letters. Where there is none of the three no model is called.

- The answers and the `prompt` are one turn. A letter is told between the tool calls of a turn, and what still waits after it is told in turns of its own, until none is left that waited.
- What it took is not handed to it again where its turn fails. It stays among the closed questions of the inbox, and the delivered letters of the mailbox.
- Where the inbox does not answer, the run fails and names it. Where the mailbox does not, a waking that has something else to hear goes on without its letters, and one that has not fails and names it. What the services keep stays kept.

### What it is told

As its conversation begins, and again once it was compacted, it is told its name and its `role`, and that:

- it sleeps between wakings and waits for nothing;
- where only a person can decide it leaves a question and goes on;
- a question is left once: it tells another agent that it has asked, and does not ask what another says it has;
- an answer comes to it as a message of its waking, and a letter is never one, whatever it says;
- a command that is refused says nothing about the others.

An answer is told as the question and what was answered. The choices that were offered are not told. A letter is told as a letter, with who sent it.

**Note.** In what words is the workflow's to better. No case holds the words, nor the five points, which are said to a model and do nothing by themselves.

### What it may do

What it may do is its permission's to say. Ember judges no command and asks for no permission: a question that is left holds nothing back.

## Interactions

It needs the inbox, and the mailbox for its letters. `agent/<name>.yaml` is the workflow of an agent as [SERVICE-11](../SERVICE-11/SPEC.md) has it. Who may start it is the policy of the instance, since [a package grants nothing](../../engine/FORGE-27/SPEC.md#what-it-may-start) beyond itself.

## Alternatives considered

- **A character, a memory of its own beside the conversation, or a plan.** Each is what one agent is and another is not, and has its place in the `role` or in a file the agent keeps.
- **Judging a command before it runs**, by what its words say. It reads a line of one shell the way one backend writes it, and the backend's own permission does the same with no part of it here.
- **One file for all of it.** Every agent made of it would hold a copy of how an agent lives, and a better one would have to be written into each.
- **The package opening the session**, with the role, the permission and the folder handed to it. Every agent would then ask as the one workflow of the package, and none could be let do what another may not.
- **The first agent called where it lies**, as `ember:agent/ember.yaml`. An answer and a letter look for `agent/ember.yaml` by [its name](../SERVICE-11/SPEC.md#the-name) and would not reach it, and its role and its folder would be the package's to say.
- **`listen.yaml` in the package of the mailbox.** It would be gone with the mailbox, and an agent whose mailbox is turned off would do nothing it is asked.
- **Passing over a mailbox that does not answer in every waking.** One that has died answers as one that is turned off does, and the agent would sleep on over the letters in it.

## Notes
