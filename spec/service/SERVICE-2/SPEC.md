# SERVICE-2: The mailbox

Status: accepted
Release: 0.14.0

## Summary

The mailbox keeps letters. One is sent to a name and waits there until someone takes what is kept under that name. It does not know who is behind a name, or whether anyone is.

## Motivation

An agent that has to tell another something cannot count on the other being there: its run may be over, or in the middle of a turn. A message handed from run to run is lost where either ends, and one put into the other's session interrupts whoever is speaking to it. A letter that waits is read when the reader comes to it.

## Rules

### What it takes

| payload | answer |
|---|---|
| `{"send": {to, text, name?}}` | `{id}`, once the letter is kept |
| `{"take": {name}}` | `{letters, remaining}`: letters that wait under the name, the first sent first, and how many still wait |
| `{"list": {}}` | `{waiting: {<name>: [letter]}, delivered: [letter]}`, the latest delivered last |

| | fields |
|---|---|
| a letter from `take` | `id`, `from: {run?, root?, says?}`, `sent_at`, `text` |
| a letter in `waiting` | those, and `from.origin`, what started the sender's run |
| a letter in `delivered` | those, `to`, `taken_at` and `taken_from: {run?, root?, origin}` |

`run` and `root` are what Forge knows of the sender, and one outside every run has neither. `says` is the `name` the sender gave itself, and nothing vouches for it.

| what | limit in UTF-16 units |
|---|---|
| `text` | 8,000 |
| `to`, `name` | 1,000 |

A letter past either is refused.

### Taking

Letters are taken as [SERVICE-1](../SERVICE-1/SPEC.md#taking) says, in the order they were sent. A letter that was taken is delivered. The latest 200 delivered are kept.

### A restart

Letters go on waiting, and ids go on counting.

## Interactions

How a letter reaches an agent, and who is woken for it, is a workflow's ([SERVICE-1](../SERVICE-1/SPEC.md#beside-the-engine)).

## Alternatives considered

- **A name that has to be registered.** The mailbox would have to know who reads, and a letter to an agent that does not run yet would be refused.
- **A second message that a letter was read.** A reader that ends between the two would be given the letter again, and would act on it twice.

## Notes
