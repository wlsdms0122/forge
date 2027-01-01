# FORGE-14: Watching runs

Status: accepted
Release: 0.15.0

## Summary

A run goes on whether or not somebody looks. This spec gives what the daemon tells of its runs: the state of each, the events of one as it happens, how full the daemon is, and what it leaves in its log. It says how many runs and steps go on at once, and how a run is cancelled.

## Motivation

A schedule starts a run in the night, a person starts one from a screen, and a service starts a third. Whoever wants to show them, to wait for one, or to know why nothing moves cannot get it from the workflows themselves, since a workflow that waits says nothing. Each reader of the daemon's log would otherwise work out for itself which runs are still alive, and one of them would be wrong after a restart.

## Rules

### Limits

| the limit | what it holds |
|---|---|
| `maximum_concurrent_steps` | how many [slots](../FORGE-3/SPEC.md#steps-and-slots) there are |
| `maximum_active_runs` | how many runs there may be that have not ended |

A step that finds no slot free waits, and those that wait are let in in the order they came. A run past the limit is refused with `RunCapExceeded` and does not start.

[A reload](../FORGE-28/SPEC.md#reading-it-again) that raises the number of slots lets in as many of those that wait. One that lowers a limit stops nothing: a step waits until fewer slots are held than there are, and a run that has begun stays.

**Note.** A `shell` whose command starts a run and waits for it holds its slot meanwhile, so where every slot is held that way nothing goes on. A `dispatch` holds none.

### A run as it is told

A run is told as a row:

| field | |
|---|---|
| `run_id` | the run |
| `workflow_name` | its [path](../FORGE-2/SPEC.md#the-path) |
| `state` | `queued` until its body begins, `running` from then on, `cancelling` once it is cancelled, `ended` |
| `principal` | who started it |
| `origin` | what started it, a [`kind` and an `id`](../FORGE-16/SPEC.md) |
| `root_id` | the run at the top of its tree |
| `parent_run_id` | the run that started it, left out where none did |
| `async` | whether it was started without being awaited |
| `enqueued_at`, `started_at`, `ended_at` | when it was let in, when its body began and when it ended, in seconds since 1970, each left out until then |
| `duration_ms`, `status`, `error` | as in [its result](../FORGE-2/SPEC.md#what-it-answers), once it has ended. The `message` is cut to its first 300 [characters](../FORGE-19/SPEC.md#texts-and-moments) |

What a run returned is not in its row.

A run is told of from the moment whoever started it is answered with its `run_id`. The daemon knows the runs that have not ended and the last 1024 that have, and none from before it started.

### The active runs

`workflow.list_active` has no fields and answers every run that has not ended, under `runs`, the oldest first. Each row has `held_slots` as well, the slots its steps hold. Beside them are `maximum_concurrent_steps`, `free_slots`, which is never less than 0, and `queued_waiters`, how many steps wait for a slot.

### Following runs

`workflow.watch` answers the runs it follows as they stand, under `runs`, the oldest first, and streams a line `{"kind":"workflow.run","run":<row>}` each time the state of one changes.

| field | |
|---|---|
| `run_id` | the run to follow, with every run below it. Left out, every run the caller may see |

A reader that is slow is told the state a run is in and not each it passed through, and holds up no run. With a `run_id` the stream ends with the line that tells that run has ended, though runs below it may go on. Where the daemon does not know the run, or knows how it ended, the answer says so by having no rows or its row, and no line follows. Without a `run_id` the stream lasts until the connection closes.

Where the daemon forgets the end of a run before a watcher has been told of it, it closes the connection of the watcher. Closing a watch stops no run.

The token of a run sees that run and those below it, and is refused with `ProtocolError` where it names another. Once the daemon has forgotten the run, it sees none that is begun below it.

**Note.** This is no wall, since `workflow.list_active` tells every token of every run that goes. What a watch would add is the runs that ended and why they failed, and a line for each change of runs that are not the caller's.

### Following one from its start

`workflow.dispatch_stream` starts a run as [`workflow.dispatch`](../FORGE-2/SPEC.md#starting-one) does, with the same fields but `async`. Its answer has the `run_id`, the `path` and the `status` `streaming`. The events of the run and of the runs below it follow, and the last line is `{"kind":"workflow.result","result":<the run's result>}`. Closing the connection does not stop the run.

The run does not wait for whoever reads the stream, and what waits for a reader that is slow is limited. Only the events of this run and of those below it count toward the limit. Where a reader has fallen behind by that much, the daemon closes the connection without a `workflow.result`, and the run goes on. How much may wait is the implementation's.

An event is a line of the kind `workflow.event`:

| field | |
|---|---|
| `event` | which event it is |
| `run_id`, `workflow_name`, `root_id`, `parent_run_id`, `origin` | as in the row of the run it is of |
| `node_id`, `parent_node_id` | the node the event is of, and the one it is in |
| `parameters` | those the run was started with, where there are any |
| `async` | `true` where the run was started without being awaited, and left out otherwise |
| `unawaited` | `true` where the run, or one between it and the one streamed, was, and left out otherwise |
| `ts` | when, in seconds since 1970 |

| `event` | when | beside it |
|---|---|---|
| `workflow.started` | the body begins | `inputs`, where there are any |
| `workflow.completed` | the run returned | `output`, `duration_ms` |
| `workflow.failed` | the run failed | `error_type`, `error_message`, `duration_ms` |
| `step.started` | a verb that reaches outside the run is called | `step`, `action` |
| `step.completed` | it returned | `step`, `output`, left out where it has no JSON form |
| `step.failed` | it failed, whether or not a `catch` takes it | `step`, `error_type`, `error_message` |
| `agent.message` | the agent of a turn has written a text | `step`, `text` |
| `agent.tool_started` | the agent of a turn calls a tool | `step`, `tool`: the `id`, `name`, `input` and `subagent` of the [tool use](../FORGE-33/SPEC.md), and its `command` where it runs one |
| `agent.tool_ended` | the call is over | `step`, `tool`: its `id` and `name`, `status`: `succeeded`, `failed` or `denied`, `output` |
| `agent.context_added` | a text a handler returned is handed to the agent | `step`, `tool`: its `id` and `name`, `text` |

A run is a node by its `run_id`, and each call of a step is a node of its own. A step is in the node of the run, or of the step whose call made it, and a run that was started by a step is in the node of that step. `step` is the statement that called the verb as the language names it, and `action` the full name of the verb.

Beside `inputs`, `output` and `text` stand a preview and a length: `input_preview` and `input_len`, `output_preview` and `output_len`, `text_preview` and `text_len`. The preview is the first 2000 [characters](../FORGE-19/SPEC.md#texts-and-moments) of the text, or of the value as JSON, and the length counts those of the whole.

The events of a turn come between the `step.started` and the end of its step, in the order the backend tells of them. A text is told once and whole, never empty and never a subagent's, and the last of them is the answer of the turn. A call whose end the backend does not tell has no `agent.tool_ended`. The work of a [compaction or renewal](../FORGE-34/SPEC.md) is not told.

**Note.** An event of an `unawaited` run may be the last that comes of it, since the stream ends with the run it was opened for. `workflow.watch` tells how such a run ends.

### What a caller says of a run

| field of a start | |
|---|---|
| `origin` | what started the run: an object of a `kind`, a text, and an `id`, a text or left out. Left out, `{"kind": "rpc"}` |
| `root` | the tree the run is put in: an object of a `root_id`, its root, and a `parent_id`, the node the run is in, or none. Left out, the run is the root of its own |
| `parameters` | an object that is written with every event of the run and every line of the log about it, and that the run does not see |
| `correlator` | a text a [service](../FORGE-26/SPEC.md#a-message) is told with each message of the run. Forge reads nothing in it |

A field of another form is refused with `ProtocolError`. A run started by another, by a step or with its token, has the parameters, the correlator and the tree of that one, and `{"kind": "workflow", "id": <its run_id>}` as its origin, whatever the request says. One a [schedule](../FORGE-31/SPEC.md#firing) starts has `{"kind": "schedule", "id": <its id>}`.

### Cancelling

`workflow.cancel` cancels the run of a `run_id` and answers the `run_id` and `cancelled`, false where no such run is active. It is refused with `PolicyDenied` to whoever [may not start](../FORGE-29/SPEC.md) the workflow of the run.

A run is cancelled as well where the connection of the `workflow.dispatch` that waits for it closes, and where [the daemon ends](../FORGE-28/SPEC.md#starting-and-ending).

A run that is cancelled fails with `RunCancelled`, which no `catch` takes. Its commands are ended and the runs it awaits are cancelled. A run it did not await goes on.

### How full the daemon is

`workflow.health` has no fields and answers how things stand:

| field | |
|---|---|
| `slots` | `max`, `free` and `waiters`, each a `run_id` and the `waited_ms` |
| `runs` | `active`, `cap`, how many were ever refused as `refused_total`, the `oldest` five, each a `run_id`, `workflow_name`, `state` and `age_ms`, and the five largest `trees`, each a `root_id`, the number of its `runs` and `names`, how many there are of each path |
| `dispatch` | `last_60s`, how many runs were let in in the last minute |
| `flags` | what may be wrong |

A flag has a `kind`, a `class` and the fields it was raised by. All waiters, runs and trees are looked at, not only those listed.

| `kind` | `class` | raised where | fields |
|---|---|---|---|
| `long_wait` | `saturation` | a step has waited for 60 seconds | those of the waiter |
| `runs_refused` | `saturation` | a run was refused in the last minute | `refused_last_60s`, `total` |
| `long_run` | `anomaly` | a run has been active for 30 minutes | those of the run |
| `big_tree` | `anomaly` | 16 runs of one tree are active | those of the tree |
| `high_rate` | `anomaly` | 30 runs were let in in the last minute | `dispatches_last_60s` |

### The log

The daemon writes what happens to the file [`[log]` `jsonl`](../FORGE-28/SPEC.md#the-configuration) names, a JSON object per line:

| field | |
|---|---|
| `timestamp`, `ts_ns` | when, a [moment](../FORGE-19/SPEC.md#texts-and-moments) and in nanoseconds since 1970 |
| `kind`, `category`, `level` | what happened, the part of the daemon it is of, and `info`, `default`, `warn` or `error` |
| `root_id`, `parent_id`, `id` | the tree and the nodes, null where it is of no run |
| `payload` | an object that tells of it |
| `parameters` | those of the run |
| `error` | a `type` and a `message`, null where nothing failed |
| `message`, `subsystem`, `process`, `pid` | a text, `forge`, and the process that wrote it |

The events of a run are written with their `event` as the `kind`, but for the two of a tool, which are not written. `schedule.fired` is a run a [schedule](../FORGE-31/SPEC.md#firing) started, and `schedule.denied` one that was refused it, with the `error` in the `payload`. Every other `kind`, and the `category` and `level` of each, is the implementation's. The previews are written, and `inputs`, `output` and `text` are not.

Before a line would make a log larger than `maximum_bytes`, the file takes the name with `.1` at its end, in place of the one that had it, and a new one begins. A `maximum_bytes` that is not positive never does so.

## Interactions

What a run answers and how it is started are [FORGE-2](../FORGE-2/SPEC.md)'s. The form of a stream is [FORGE-19](../FORGE-19/SPEC.md#streams)'s.

## Alternatives considered

- **Keeping what was streamed for whoever connects late.** The daemon would hold every text of every agent for a reader that may never come.
- **Ending a run whose stream is closed.** A screen that is closed is not somebody who gives up the work.
- **A place in the stream for every state a run passed through.** A reader that stops reading would hold up the runs, or the daemon would hold their history.
- **Passing over events for a reader of a stream that is slow.** The state of a run says all that the states before it did, and an event says nothing of another. A reader would show a run with a hole in it and not know.
- **Holding the run until the stream is read.** A screen nobody looks at would stop the work, and the slots its steps hold with it.
- **Sending only the events of awaited runs.** What to show is the reader's to choose, and it can only leave out what it is told.

## Notes

**Note.** What no case holds: a run that is `queued`, since it is let in and begun together; `long_wait` and `long_run`, which take minutes; the forgetting of an end a watcher has not read, and a cut in what is told to a slow one, since how slow a reader has to be is the system's; the closing of a stream whose reader has fallen behind, since how far is the implementation's; and `agent.context_added`, which needs a backend whose tools call back.
