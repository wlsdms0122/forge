# FORGE-33: Handlers of a session's events

Status: accepted
Supersedes: FORGE-24
Release: 0.21.0

## Summary

An invoke may bring handlers for what happens to its session: the conversation started or lost its context, a turn is about to go or is over, a tool is about to run or has. This spec gives the events, what each handler is handed and what its answer does, and how the handlers of two invokes on one session stand together.

## Motivation

What an agent must have read before its first task, it must read again once its conversation was compacted, and that can happen between any two turns, or inside one. A workflow cannot see it from its body. Nor can it see a tool call, which happens inside another program: whoever wants a person to approve a command, or wants the agent told something as soon as a file was written, or wants to know which tool calls ran before a turn failed, needs to stand between the agent and its tool on whichever backend runs it.

## Rules

### Events

`events` makes the `Forge.Events` that the `on` of an `invoke` takes. Each parameter is an event, and an event left out has no handler.

| event | handed | returns | happens |
|---|---|---|---|
| `session_start` | | | the session begins, or begins again because its conversation is gone or left |
| `context_start` | | | the conversation holds nothing of the context the handler builds |
| `turn_start` | the prompt, a `String` | | a turn is about to go |
| `turn_end` | a `Forge.Turn` | | the turn is over |
| `tool_start` | a `Forge.ToolUse` | `Forge.ToolDecision?` | a tool is about to run |
| `tool_end` | a `Forge.ToolUse` and a `Forge.ToolOutcome` | `String?` | the call is over |

Handlers of the first four run in the session: an `agent` in one is a turn of it. Handlers of the last two are isolated closures and run apart from it.

A handler is of the run that opened its invoke, whichever run below it sent the turn: what it starts is [granted](../FORGE-29/SPEC.md#the-policy) to that run and started by it.

### Events of a session

`session_start` happens as a session is made, as one that lost its conversation or renewed with an empty journal starts anew, and as [the agent leaves it for an empty one](../FORGE-35/SPEC.md#the-conversation). `context_start` happens with it, and at every [compaction or renewal](../FORGE-34/SPEC.md#after-a-compaction-or-renewal), whoever did it. An event that happened is due until a handler has run for it to its end.

No turn goes into a conversation while an event is due that the invoke has a handler for: the handler runs first, `session_start` before `context_start`. An event without a handler stays due, past the invoke where the session is kept, and the first invoke that brings one runs it. An event that is not due calls nothing, so a body that sends no turn has neither handler called.

- A handler that fails fails the turn it ran before, which does not go, and the event stays due.
- The turns of a handler wait for the events before its own alone. One that happens again while its own handler runs is due at the next turn after it.
- A turn that finds the conversation gone goes again in the new one, after the handlers that are due there. What came before the turn is not repeated.

### Events of a turn

`turn_start` and `turn_end` are called for every turn the body sends, and for none a handler sends. `turn_start` comes after the handlers of the session that were due. Where it fails, the turn does not go. `turn_end` is called for every turn `turn_start` was reached for, whether there is a handler of the start or not, and however the turn ended.

An invoke that is out of time and a run that is cancelled begin no step more. The handlers of what is open then, a turn or a call, are called, and the first step of one fails it.

A `Forge.Turn`:

| field | type | |
|---|---|---|
| `prompt` | `String` | |
| `failed` | `Bool` | |
| `text` | `String` | what the turn returned, or the message of its failure |
| `tools` | `Array<Forge.ToolCall>` | the calls observed during the turn, in the order they started, whether or not a tool has a handler and whether or not the turn failed. A call that started without an observed end stands with `failed` |
| `unread` | `Array<String>` | [what no agent is known to have read](#what-goes-unread) |

A `Forge.ToolCall` has the `use`, the `outcome`, and `added_context`, what `tool_end` returned at the call and the agent was handed, or null. The `output` of the outcome and the `added_context` are the first 300 [characters](../FORGE-19/SPEC.md#texts-and-moments) of theirs.

The `agent` step of a turn that failed fails as the turn did, whatever its `turn_end` does. A `turn_end` that fails after a turn that returned fails the step with its own failure, and the turn stays in the conversation.

### Events of a tool

Every call of a tool that the backend tells Forge of has both events, once each. The calls are those of the turns of the body, of the turns a handler sends, of a compaction, and of a subagent.

A `Forge.ToolUse`:

| field | type | |
|---|---|---|
| `id` | `String` | the same at the start and the end of a call, and another for every other call of the turn |
| `name` | `String` | the backend's own name for the tool |
| `input` | `Any` | what the agent called it with |
| `command` | `String?` | the command line, where the call runs one |
| `subagent` | `Bool` | whether a subagent made the call |

The tool waits for `tool_start`, whose answer decides on it:

| `Forge.ToolDecision?` | |
|---|---|
| `allow` | that the permission of the session does not grant the call no longer keeps the tool from running |
| `deny(reason: String)` | the tool does not run, and the agent reads the reason where it would have read the output |
| null | the call is held to the permission of the session, as without a handler |

A backend may refuse an allowed call for another reason, as `claude` does where a rule forbids the tool or has a person asked. The call is then over as one that failed.

A `Forge.ToolOutcome` is a `status` and an `output`:

| `status` | | `output` |
|---|---|---|
| `succeeded` | the tool did what it was called for | what it returned |
| `failed` | it did not: it erred, the backend refused it, its handler failed, or the agent ended before the call did | why |
| `denied` | `tool_start` denied it | the reason |

A handler that fails fails the turn. The tool of a failed `tool_start` does not run, the agent starts no other, and the `agent` step fails with the failure of the handler, the first where there are several.

Handlers of calls made at once run beside one another, and a turn is over once they are. While a call waits for one its turn holds [no slot](../FORGE-3/SPEC.md#steps-and-slots).

Where a backend does not tell of the end of a call, its `tool_end` comes as the agent ends, with the end the agent's own record has of it, and with `failed` where it has none.

No session is around a tool handler, so an `agent` or a `compact` in it is refused as one outside every invoke. An `invoke` in it opens a session of its own, and [may not name the one its turn belongs to](../FORGE-35/SPEC.md#one-at-a-time).

A backend that cannot be made to call the two, or cannot be told what a handler decided, fails the turn with `BackendHookUnsupported`. In the first case the agent is not started, and an invoke without a handler for either is not asked for it. In the second the tool does not run.

A `codex` backend cannot be made to call the two where one of these holds:

| | |
|---|---|
| the permission | has `--profile`, `--ephemeral`, `--ignore-user-config`, `--ignore-rules`, `--cd` or `-C` among its words |
| the settings of `codex` | turn its hooks off, or do not trust one |
| `codex` | lets a tool run though its hook failed, or does not say which hooks it runs |

**Note.** The words are those `codex app-server`, which is asked, does not take or would look elsewhere for. The first `codex` seen to keep a tool from running where its hook fails was 0.173.0. A case holds that one that does not say is not started. `codex` has no answer that allows a call. A call it has no hook for, as a search of the web, has neither event and stands in `tools` alone.

An `agy` backend cannot where its settings turn its hooks off, or where it does not say which hooks it runs.

### What is added to a call

What `tool_end` returns is a text for the agent that made the call. Null and an empty text are none. The agent reads it with the next request the backend makes of the model, after the output of the call and apart from it, and the output stays what the tool returned. A text returned at a call of a subagent is read by that subagent and not by the agent of the turn.

A text is handed over with the answer that ends its call, a denial among them. An `agy` backend takes none there, and is handed the texts of an agent's calls ahead of the next request that agent makes. Where the backend waits for no answer, a text for the agent of the turn goes with the next answer that ends a call of that agent. The texts that wait go in the order they were returned, as many as one answer has room for. Between two stand two line ends, whatever the first ends with, and they are counted.

| backend | room |
|---|---|
| `claude` | 10,000 units of UTF-16 |
| `codex`, `agy`, `openai-compat` | no limit |

A text that is longer alone is never handed over.

An `openai-compat` agent is sent the texts of the calls its model made at once as one `user` message after the outputs of them all: a line `<workflow>`, the texts, a line `</workflow>`, and nothing else. A text goes as it is, one that holds such a line as well, so what ends the texts is the last line of the message. A line end is put after the last text, though it ends with one itself.

**Note.** The 10,000 is what `claude` was seen to read in version 2.1. `codex` is told to set no limit, and what an `openai-compat` agent reads Forge sends itself.

### What goes unread

A text is unread where Forge did not hand it over: it was too long, or its call was over only as the agent was. So is every text of a turn that failed, since how far its agent read is not known, and every text returned in a compaction.

Each `turn_end` is handed, in `unread`, the texts its own invoke's `tool_end` returned that went unread since the `turn_end` before, whole and in the order they were returned. Those of a turn a handler sent, and of a compaction, go to the end of the next turn of the body. No text that goes unread fails a turn.

### Two invokes on one session

An invoke that [joins](../FORGE-35/SPEC.md#which-session) a session adds its handlers to those around it until it ends. For each event the handler of the invoke around runs first, and then the joining one's.

- A start that fails around is the failure of both, and the joining one's is not called. An end is called for both, whatever the first did, and where both fail the failure of the one around is the event's.
- A denial of either stands, and what the one around denied the joining one is not asked about. Past that the decision is the joining one's, and the one around's where it returned null.
- Where both ends return a text, the agent reads both, the one around's first, two line ends between them.

### The hook of a backend

`forge hook` is what a backend runs around a tool. It reads the hook's name from `FORGE_HOOK` in its environment, hands its standard input, a JSON value, to `hook.call` under that name, writes what that answers and exits as it says. Where it could not ask, whatever the reason, a missing or empty `FORGE_HOOK` or no daemon to answer among them, it exits with 2 and writes nothing to its standard output.

| `hook.call` | |
|---|---|
| takes `hook` | the name Forge gave the hooks of one process of an agent |
| takes `payload` | what the backend wrote |
| answers `output`, `exit_code` | what the hook writes and exits with |

Forge passes `FORGE_HOOK` in the environment of each agent process whose turn has a tool handler, and removes `FORGE_HOOK` from the environment of a turn without one, including any inherited value. A name is gone with the process it was given for. One no process waits under is refused with `BackendHookUnknown`, and a request without a `hook` with `ProtocolError`.

**Note.** 2 is what a backend blocks a tool on, so no tool runs past a daemon that is gone. Keeping the name in `FORGE_HOOK` keeps the hook command constant across turns and lets `agy` share its read-only hook directory across turns and sessions. What a payload and an output hold is between Forge and the backend, and no one else calls this.

## Interactions

Sessions, names and the settings a joining invoke has are [FORGE-35](../FORGE-35/SPEC.md). What a compaction or renewal is, and when one is done, is [FORGE-34](../FORGE-34/SPEC.md).

## Alternatives considered

- **An `allow` that overrules whatever forbids the tool.** The words of a permission are the backend's, and Forge would have to read out of them what they forbid and take it back.
- **Handlers kept with a named session.** They are closures of a run and end with it, and an invoke written without them would run code its file does not show.
- **Telling the body that the conversation was compacted.** Every body would ask before every turn, and could not ask inside one.
- **Matching the tools a handler wants in a pattern.** A handler that returns null for the rest says the same in the language there is.
- **Adding a returned text to the output of the tool.** The agent could not tell what the tool said from what the workflow did.
- **Naming the event in the mark of a text**, as `<tool_end>`. It says when the text came and not whose it is, and reads as the output of the tool.
- **Leaving `tools` empty on a failed turn.** A workflow deciding whether to retry or continue after a mid-turn failure could not tell whether any tool had already run.

## Notes

**Note.** What a failure logs beside the one a step fails with is held by no case.
