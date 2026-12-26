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
| the letters of one take, as JSON | 9,300 |

A letter past the first or the second is refused. A take gives as many letters as stay within the third, and one at least, whatever it comes to.

### Taking

- A letter goes to one take. Of two that take one name at once, one gets it.
- A letter that was taken is delivered, read or not, and waits no more. The latest 200 delivered are kept.
- A take whose caller leaves before the answer gives its letters back, each to its place among those that wait. This holds for the latest 200 takes that found something.
- Whoever may call the mailbox may take under any name.

### A restart

Letters go on waiting, and ids go on counting. A take from before it gives nothing back.

## Interactions

How a letter reaches an agent, and who is woken for it, is a workflow's ([SERVICE-1](../SERVICE-1/SPEC.md#beside-the-engine)).

## Alternatives considered

- **A name that has to be registered.** The mailbox would have to know who reads, and a letter to an agent that does not run yet would be refused.
- **A second message that a letter was read.** A reader that ends between the two would be given the letter again, and would act on it twice.

## Notes

**Note.** A take is held to 9,300 units because the backend that reads the least at once from a tool's end, `claude`, reads 10,000, and the rest is for what a workflow says of the letters.
