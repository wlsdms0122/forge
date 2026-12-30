# SERVICE-6: Ember

Status: accepted
Superseded-By: SERVICE-10
Release: 0.15.0

## Summary

Ember is an agent that comes with Forge. It keeps one conversation, sleeps until something wakes it, does what there is to do, and leaves to a person what only a person can decide. It is used as it is, or made into others.

## Motivation

The engine has no agent, and says that one is a composition ([FORGE-1](../../engine/FORGE-1/SPEC.md#what-is-above)). Whoever wants one that lives on then has to find the composition alone: that a conversation is told who it is again once it was compacted, that an answer is told in words and not shown among the choices, that a refused command is taken by a model for all of them. Each is easy to get wrong, and none of them is what the agent is for.

## Rules

### Two files

| file | whose | what it holds |
|---|---|---|
| `agent/<name>.yaml` | the user's | the `invoke` that opens the session, with its `model`, `permission` and `cwd`; the name of the conversation it goes on with; the `role` |
| `ember/turn.yaml` | the user's as well, and not meant to be changed | one waking: what the agent is told of how it lives, and what it hears |

- `agent/ember.yaml` is the first of its kind, and a copy of it under another name is another agent, with its own principal, memory, questions and letters.
- Both are the instance's once they are [copied](../SERVICE-9/SPEC.md#what-is-there-to-copy). A newer `ember/turn.yaml` is taken up by copying it again.
- `ember/turn.yaml` joins the session of the `invoke` that dispatches it and opens none. So the policy knows each agent by its own file.

### A waking

A waking is one run of the agent's workflow ([SERVICE-8](../SERVICE-8/SPEC.md#the-name)). It hears, in this order: the answers to what it left, what it is asked with `prompt`, and its letters. Where there is none of the three no model is called.

- The answers and the `prompt` are one turn. The letters are the turns after it, until none is left that waited.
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

It needs both services, and `agent/<name>.yaml` is the workflow of an agent as [SERVICE-8](../SERVICE-8/SPEC.md) has it.

## Alternatives considered

- **A character, a memory of its own beside the conversation, or a plan.** Each is what one agent is and another is not, and has its place in the `role` or in a file the agent keeps.
- **Judging a command before it runs**, by what its words say. It reads a line of one shell the way one backend writes it, and the backend's own permission does the same with no part of it here.
- **One file for all of it.** Every agent made of it would hold a copy of how an agent lives, and a better one would have to be written into each.

## Notes

