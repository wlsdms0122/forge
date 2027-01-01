# FORGE-7: Compacting a conversation

Status: accepted
Superseded-By: FORGE-34
Release: 0.15.0

## Summary

A conversation grows with every turn, and every turn reads all of it. Compacting puts something shorter in its place. This spec says when Forge compacts the conversation of a kept session, how a workflow asks for it, whose compaction is used, and what a session is after one.

## Motivation

A named session goes on for as long as someone names it. Left to the backend, its conversation is compacted where it no longer fits, which is in the middle of whatever turn meets the limit, after many turns have paid for all of it. A backend that has no such thing fails there. A workflow that would do it itself would have to know the size, and whether the last run left a turn half done.

## Rules

### Size

The size of a conversation is what its next turn reads, in tokens: what the last request of the last turn read, cached or not, and what it answered. It is known once a turn told it, and unknown again from a compaction until the next turn does. An endpoint tells it where it counts tokens, and `codex` in the record it keeps of itself. A conversation whose size is not known is not compacted for its size.

### When Forge compacts

Forge compacts the conversation of a named session as the first turn of an invoke is about to go, and not for an invoke that sends none, where one of these holds:

- its size is above the limit of the session;
- its size is above `cold_compact_floor`, and it was last used longer ago than the cache of its backend stands.

| backend | its cache stands for |
|---|---|
| `claude` | an hour |
| `codex`, `agy`, `openai-compat` | not known, so the floor compacts nothing |

`compact` says what the limit is, a case of the enum `Forge.Compaction`:

| case | |
|---|---|
| `auto` | the limit is `context_limit` |
| `limit(tokens: Int)` | the limit is `tokens`, above 0, in place of `context_limit` |
| `none` | the session is compacted for neither |

`context_limit` and `cold_compact_floor` are of the `[session]` table of the configuration. Neither has a default, and one that is left out compacts nothing. A limit of 0 tokens or fewer is refused with `AgentValidationError` as the invoke opens.

Between two turns of one invoke Forge compacts nothing by itself. So a session without a name is compacted by a `compact` step or by its backend alone.

**Note.** The turns of a body stand on one another, and only its author knows where what came before can be lost. The hour was observed and is no promise of `claude`'s. It is longer than a case waits, so a conversation that is compacted for its floor is held by none.

### Asking for it

`compact` takes nothing and compacts the conversation of the session around it, whatever the session's own `compact` says. It returns `true` once that is done, and `false` where there is nothing to compact: no turn has gone into the conversation since it was opened or last compacted. Outside a session it is refused as [an `agent` is](../FORGE-21/SPEC.md#a-turn).

### Whose compaction

`compact_mode` is a case of the enum `Forge.CompactionMode`:

| case | |
|---|---|
| `auto` | the backend's own where it has one, and Forge's where it has none |
| `provider` | the backend's own. An invoke on a backend that has none is refused with `AgentValidationError` as it opens |
| `builtin` | Forge's |

It holds for what Forge starts, by itself or for a `compact` step. A `claude` backend has a compaction of its own, and `codex`, `agy` and `openai-compat` have none.

**Note.** `agy` has a `/compact`, and version 1.6 was seen to hand it to the model as a prompt in some conversations that were opened with an agent, and to compact nothing there.

Forge's compaction is a turn that asks the conversation for a summary of itself. The prompt is the text of the file that `compaction_prompt` in `[session]` names, or one that ships with Forge. The summary is what stands in the answer between the first `<summary>` and the last `</summary>`, or all of the answer where there are none, without the blank space around it. The session then opens a new conversation, and its first turn goes with the summary before its own prompt: a line `<summary>`, the summary, a line `</summary>`, an empty line and the prompt, and nothing else. A summary that no turn has gone with waits, past the invoke and past a restart where the session is kept. A turn that goes with it and fails does not use it up: the next invoke opens another conversation with it.

### After one

A session is the same after a compaction, with its name, its settings and its turns counted on. `compactions` is one more, a compaction the agent did inside a turn counted as well, and [`context_start` is due](../FORGE-33/SPEC.md#events-of-a-session). `session_start` is not, though Forge's compaction opened a new conversation.

A compaction that fails fails the turn or the step it was done for, as a turn would. One that ended well and left the conversation as it was, and a summary that is empty, fail with `BackendProtocolViolation`. The session stays in the conversation it had.

Where the backend no longer has the conversation it is asked to compact as an invoke takes the session up, the name [starts a new one](../FORGE-21/SPEC.md#what-a-named-session-keeps), and a `compact` step returns `false`.

## Interactions

A kept session has the `compact` and the `compact_mode` it was made with ([FORGE-21](../FORGE-21/SPEC.md#what-a-named-session-keeps)). The prompt for the summary is the one text Forge cannot do without ([FORGE-1](../FORGE-1/SPEC.md#what-a-model-is-told)).

## Alternatives considered

- **Compacting as soon as a turn passes the limit.** The body would lose what its next turn stands on, and a session no one takes up again would be compacted for nothing.
- **A default limit.** What a conversation may hold is its model's, and Forge does not know which that is.
- **A sentence of Forge's that says what the summary is.** It would be in one language whatever the conversation is in, and nobody who runs the instance could change it. The prompt for the summary can ask for it.
- **Dropping the oldest turns.** What was asked first is often what still holds.

## Notes

**Note.** Nothing beside the summary tells the model that an earlier conversation stood in its place. The prompt that ships asks the summary to begin by saying so, and one that takes its place has to ask for it as well.

**Note.** How good a summary is, and what a backend's own compaction keeps, are held by no case.
