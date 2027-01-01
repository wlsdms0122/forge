# FORGE-34: Compacting and renewing a conversation

Status: accepted
Supersedes: FORGE-7
Release: 0.21.0

## Summary

A kept session's backing conversation is replaceable. When a conversation grows past its size, goes cold, is asked to compact, cannot continue under an invoke's settings, or is lost by its backend, Forge replaces it through one path: session renewal. This spec says when Forge compacts or renews a conversation, how a summary is produced from the old conversation or from Forge's session journal, what the journal holds and how it is protected, and what a session is after a renewal.

## Motivation

A named session outlives any single backend conversation. It may need a new conversation because the old one grew too large, because its settings moved to another backend or an incompatible backend agent, or because the backend dropped the conversation. Handling each case differently leaves callers losing context whenever the old conversation cannot be asked to summarize itself. Routing every replacement through one renewal path, backed by a backend-agnostic session journal, preserves continuity across all of them without reading backend-private files.

## Rules

### Size

The size of a conversation is what its next turn reads, in tokens: what the last request of the last turn read, cached or not, and what it answered. It is known once a turn told it, and unknown again from a compaction or renewal until the next turn does. An endpoint tells it where it counts tokens, and `codex` in the record it keeps of itself. A conversation whose size is not known is not compacted for its size.

### When Forge compacts

Forge compacts the conversation of a named session as the first turn of an invoke is about to go, and not for an invoke that sends none or that renews the session for changed settings, where one of these holds:

- its size is above the limit of the session;
- its size is above `cold_compact_floor`, and it was last used longer ago than the cache of its backend stands.

| backend | its cache stands for |
|---|---|
| `claude` | an hour |
| `codex`, `agy`, `openai-compat` | not known, so the floor compacts nothing |

`compact` is optional on `invoke`, a case of the enum `Forge.Compaction`:

| case | |
|---|---|
| `auto` | the limit is `context_limit` |
| `limit(tokens: Int)` | the limit is `tokens`, above 0, in place of `context_limit` |
| `none` | the session is compacted for neither |

Left out on a new session it is `auto`; left out on a kept session it leaves the session's own setting as it was.

`context_limit` and `cold_compact_floor` are of the `[session]` table of the configuration. Neither has a default, and one that is left out compacts nothing. A limit of 0 tokens or fewer is refused with `AgentValidationError` as the invoke opens.

Between two turns of one invoke Forge compacts nothing by itself. So a session without a name is compacted by a `compact` step or by its backend alone.

**Note.** The turns of a body stand on one another, and only its author knows where what came before can be lost. The hour was observed and is no promise of `claude`'s. It is longer than a case waits, so a conversation that is compacted for its floor is held by none.

### Asking for it

`compact` takes nothing and compacts the conversation of the session around it, whatever the session's own `compact` says. Where a renewal is pending for changed settings, `compact` carries out that renewal. It returns `true` once that is done, and `false` where there is nothing to compact: no turn has gone into the conversation since it was opened or last compacted, or the conversation was lost with an empty journal. Outside a session it is refused as [an `agent` is](../FORGE-35/SPEC.md#a-turn).

### Whose compaction

`compact_mode` is optional on `invoke`, a case of the enum `Forge.CompactionMode`:

| case | |
|---|---|
| `auto` | the backend's own where it has one, and Forge's where it has none |
| `provider` | the backend's own. An invoke on a backend that has none is refused with `AgentValidationError` as it opens |
| `builtin` | Forge's |

Left out on a new session it is `auto`; left out on a kept session it leaves the session's own setting as it was.

It holds for what Forge starts for size, cold cache or a `compact` step on the same conversation. A `claude` backend has a compaction of its own, and `codex`, `agy` and `openai-compat` have none.

**Note.** `agy` has a `/compact`, and version 1.6 was seen to hand it to the model as a prompt in some conversations that were opened with an agent, and to compact nothing there.

### Session renewal

Forge's `builtin` compaction, a setting change that the backend cannot continue in place ([FORGE-35](../FORGE-35/SPEC.md#what-a-named-session-keeps)), and a lost conversation on the first turn of an invoke all go through one path: session renewal.

A renewal produces a summary through two sources in order:

1. **Self-summary**: where the prior conversation is reachable (its provider is configured, its handle decodes, and its permission validates and can continue), Forge sends the compaction prompt to that conversation. For `builtin` compaction alone, a failure fails the compaction; for a renewal across changed settings, any failure other than cancellation falls back to the journal.
2. **Journal summary**: where the prior conversation cannot be asked or self-summary failed, Forge reads the session's journal. Where the journal holds entries, Forge sends `<conversation>\n<journal>\n</conversation>\n\n<compaction_prompt>` to an ephemeral conversation on the target backend. Where the journal is empty and self-summary failed against a reachable prior conversation, Forge fails the renewal with that failure and leaves the session, its record, and its journal untouched. Where no prior conversation can be asked (including a lost conversation) and the journal is empty, no summary turn runs and the session opens a fresh empty conversation.

The compaction prompt is the text of the file that `compaction_prompt` in `[session]` names, or the one that ships with Forge. The summary is what stands in the answer between the first `<summary>` and the last `</summary>`, or all of the answer where there are none, without the blank space around it.

The session then opens a new conversation on the target backend, and its first turn goes with the summary before its own prompt: a line `<summary>`, the summary, a line `</summary>`, an empty line and the prompt, and nothing else. A summary that no turn has gone with waits, past the invoke and past a restart where the session is kept. A turn that goes with it and fails does not use it up: the next invoke opens another conversation with it.

Neither the journal sent to a summary turn nor the summary returned or prepended to a turn is written to the daemon's log.

### The session journal

For each named session Forge keeps a rolling journal of what it observed on turns outside `context_start` handlers: each turn's prompt and attachment paths and kinds (without attachment bytes), streamed assistant messages, tool calls and outcomes, texts added by `tool_end` handlers, and each turn's final reply or failure message.

- A journal file is created with owner-only permissions (`0600`).
- Each entry's text and the journal file's total size are bounded. When trimming to fit the bound, tool outputs and inputs are reduced before prompts, added context, or replies are dropped, and a leading summary entry is kept.
- Incomplete or malformed lines left by an interrupted write are ignored on read, and the next append begins on a new line.
- Replacing a conversation with a summary replaces the journal with that summary entry. A backend's own compaction appends a marker without discarding prior fallback entries. Clearing a conversation, deleting a session, or expiring a session removes its journal.

### After a compaction or renewal

A session renewed with a summary keeps its name, its updated settings and its turns counted on, and [`context_start` is due](../FORGE-33/SPEC.md#events-of-a-session). `session_start` is not due. `compactions` is one more when the renewal was for compaction (including a compaction the agent did inside a turn), and unchanged when it was for changed settings or a lost conversation.

A session renewed with an empty journal starts anew: `turns` resets to 0, `context_tokens` is unknown, and both `session_start` and `context_start` are due.

A compaction or renewal that fails fails the turn or the step it was done for, as a turn would. One that ended well and left the conversation as it was, and a summary that is empty, fail with `BackendProtocolViolation`. On any failure before a new conversation is committed, the session, its stored record and its journal stay as they were.

## Interactions

How an invoke's settings reconcile against a kept session is [FORGE-35](../FORGE-35/SPEC.md#what-a-named-session-keeps). The prompt for the summary is the one text Forge cannot do without ([FORGE-1](../FORGE-1/SPEC.md#what-a-model-is-told)).

## Alternatives considered

- **Compacting as soon as a turn passes the limit.** The body would lose what its next turn stands on, and a session no one takes up again would be compacted for nothing.
- **Reading backend transcript files (`~/.claude`, `~/.codex`, `~/.gemini`).** Their formats are private to each backend and change between releases, and `openai-compat` has none on disk.
- **Reading `forge.log.jsonl` for renewal.** It rotates globally, can be turned off, omits tool events and truncates prompts.
- **A separate prompt for journal renewal.** One configurable `compaction_prompt` keeps Forge's built-in text to a single file.
- **Skipping self-summary via a caller flag.** One uniform rule (try the live conversation first, fall back to the journal) keeps the contract small.

## Notes

**Note.** Nothing beside the summary tells the model that an earlier conversation stood in its place. The prompt that ships asks the summary to begin by saying so, and one that takes its place has to ask for it as well.

**Note.** How good a summary is, what a backend's own compaction keeps, and journal file layout on disk are held by no case.
