# SERVICE-7: Jobs

Status: accepted
Supersedes: FORGE-11
Release: 0.16.0

## Summary

The service `job` keeps the record of a piece of work that outlives the sessions that do it: what is to be done, how far it has come, and who did what. Whoever picks the work up next goes on from that alone. This spec says what is written on a job, how several change it at once, and how it tells that a run which had a hand in it is over.

## Motivation

Work that takes several agents, or one agent several times, has to be told of somewhere that none of them owns. A file they share would do until two of them write it at once, or until one ends without having said so. What such a record needs of Forge is who asks and whether a run is over, and Forge tells any service both ([FORGE-26](../../engine/FORGE-26/SPEC.md#a-message), [FORGE-14](../../engine/FORGE-14/SPEC.md#following-runs)). So it stands beside the engine, and can say what the engine could not: which words a status has.

## Rules

What [SERVICE-9](../SERVICE-9/SPEC.md) says of a request holds here. The command is `forge-job`.

### A job

| field | |
|---|---|
| `id` | an id, written as [that of a schedule](../../engine/FORGE-31/SPEC.md#an-id) is. No other job has it |
| `title` | what it is, a text that is not blank |
| `status` | [how far it has come](#a-status), left out where nobody said |
| `brief` | what is to be done, a text, empty where none was given |
| `refs` | what to read for it outside the job, in the order it was added: objects of a `ref`, a text that is not blank and that no other of them has, and its `note` or none |
| `plan` | its steps, in the order they were written, one that was added later after those there were: objects of an `id`, a whole number from 1 to 9223372036854775807 that no other item of the job has, a `desc`, a text that is not blank, and its `status` or none |
| `parent_job` | the job it is a part of, left out where there is none |
| `comments` | in the order they came: objects of a `ts`, when, a `by`, who, and a `note` |
| `runs` | [the runs that took it up](#the-runs-of-a-job), in the order they did |
| `created_at`, `updated_at` | when it was made and last updated |
| `created_by`, `updated_by` | who did |

Who did is an object of the `principal` that asked and the `run` it asked from, left out where it was from none. Every request has a `principal`, so one is missing only where a file that was brought from elsewhere does not know it.

An id is told as it was written when the job was made, in whatever case of its letters a request writes it.

### A status

| `status` | the work, or the item |
|---|---|
| `todo` | is not begun |
| `doing` | is begun |
| `blocked` | waits for an answer from outside those who do it, or for another job |
| `done` | is done |
| `dropped` | is given up |

Any other is refused. The service sets none by itself, whatever becomes of a run.

### Requests

| kind | takes | is answered with |
|---|---|---|
| `create` | `title`, and `id`, `status`, `brief`, `refs`, `plan` and `parent_job` or not | the `id`, and the `status` where there is one |
| `show` | `id` | the `job`, the `active` runs, and the `children`: the `id`, `title` and `status` of each job it is the parent of, in the order they were made |
| `list` | `status`, `ref` and `parent_job`, each or not | the `jobs` that have all that is written, the one last updated first, and the [`unreadable`](#what-is-kept) |
| `update` | `id`, and `note`, `brief`, `ref`, `item` and `status`, each or not | the `id`, and the `status` where there is one |
| `delete` | `id` | an empty object |

A row of `jobs` has the `id`, `title`, `updated_at` and `active` of the job, and its `status` and `parent_job` where it has them.

- **`create`.** An `id` left out is made. In `refs` a text stands for a reference without a note, and in `plan` for an item without a status. The references are added one after another, each as an `update` adds one. An item without an `id` is given the number after the highest there is, or 1, in the order of the list, once the numbers written are taken. An id that is taken, a number two items write, an item that is left no number to be given, and a parent that is not there are refused.
- **`update`** changes what it writes and nothing else. `note` is added as a comment. `brief` and `status` are set. `ref`, written as in `refs`, is added, and where the job has the reference its note is set where one is given. `item`, an object of an `id` and of a `desc` and a `status` or not, sets what it writes on the item of that number, or adds one, which has to have a `desc`. One that writes nothing beside the `id` is an update as any other, by which a run says no more than that it takes the job up.
- **`delete`** is refused for a job that has children, and the message names them. So no request takes away the job a `parent_job` names, but where [the file of the child does not read](#what-is-kept).
- `show`, `update` and `delete` refuse an `id` of no job. A `list` with the `parent_job` of none is answered with no `jobs`.

A request is carried out whole or, where it is refused, not at all. Of two updates that come at once neither undoes what the other wrote, unless both set one thing.

### The runs of a job

A run takes a job up as it first updates it. To make it or to read it is not to take it up. The job has one row for each such run.

| field | |
|---|---|
| `run` | the id the [run](../../engine/FORGE-2/SPEC.md#what-it-answers) goes by |
| `attached_at` | when it took the job up |
| `result` | once the run is over: `ok`, `failed`, or `unknown` where nobody could tell the service how it ended. Left out while the run goes |
| `ended_at` | when it ended, where the `result` is `ok` or `failed` |
| `error` | where it is `failed`, the `type` and the `message` that [the row of the run](../../engine/FORGE-14/SPEC.md#a-run-as-it-is-told) tells |

That a run is over is no update of the job: `updated_at` and `updated_by` stay.

The `active` runs of a job are the ids of those that took it up and go. The run that asks is not among them.

Whoever was answered that a run is over, and then asks for a job, does not read that the run goes. A run that goes is not told to be over.

### What is kept

Each job has a file of its own, `<id>.json`, in the directory `forge-job serve --directory` names, and a request changes the file of one job. The files are read as the service starts. One that does not read, or holds the job of another id, is left as it is and does not stop the others from being served:

- `list` names it among the `unreadable`, without its extension, in the order of the names.
- Its id is not free. `show`, `update` and `delete` refuse it, and so does `create`, as an `id` and as a `parent_job`.
- Its children are served as they are, with their `parent_job`, and `list` finds them by it.
- What it says is not known, so it is no child of any job, and does not keep its parent from being deleted.

One process keeps a directory, as [one keeps a file](../SERVICE-9/SPEC.md#what-is-kept).

**Note.** The jobs a daemon before 0.16 kept are not read. Something else kept them, in another place, so they are not what an earlier version of this service kept. Whoever still works from them brings them over.

### The command

Each prints for a person, and with `--json` what the service answered. `<json>` is a list as `refs` or `plan` takes it.

| `forge-job` | sends |
|---|---|
| `create --title <text> [--id <id>] [--status <status>] [--brief <text>] [--refs <json>] [--plan <json>] [--parent-job <id>]` | `create` |
| `show <id>` | `show` |
| `list [--status <status>] [--ref <text>] [--parent-job <id>]` | `list` |
| `update <id> [--note <text>] [--brief <text>] [--status <status>] [--ref <text> [--ref-note <text>]] [--item <number> [--item-desc <text>] [--item-status <status>]]` | `update` |
| `delete <id>` | `delete` |

Each sends with [`forge service send`](../../engine/FORGE-30/SPEC.md#the-commands), by the `forge` that `FORGE_BIN` names, or else the first on `PATH`. The daemon and the token are those `forge` takes from the environment, and the command [writes](../../engine/FORGE-30/SPEC.md#what-it-writes) and [exits](../../engine/FORGE-30/SPEC.md#how-it-exits) as `forge` does, but for one status: a text that is not the JSON an option takes is refused with 64, as is every other argument that has not the form the table gives it. Nothing is sent then.

## Interactions

The token of a run ends with the run for a [`service.send`](../../engine/FORGE-29/SPEC.md#a-token), so a process that a run left behind cannot write on a job. Whoever may send to the service may do all of this to every job.

A job starts nothing and wakes nobody. A run that closes the last part of a job tells whoever waits for it by a [letter](../SERVICE-2/SPEC.md), or starts the run that goes on.

A question in the [inbox](../SERVICE-4/SPEC.md) may end with the run that asked it. A job that is `blocked` holds its question past every run, in a comment.

## Alternatives considered

- **Jobs in the engine.** Every workflow could then share a job without anybody running a service. But what a job needs of the engine, who asks and whether a run is over, the engine tells any service, and which words a status has would be the engine's to say. That a job is shared only where the service runs is as with questions and letters: an instance declares what its workflows work with, and since the service comes with Forge, it is the same one wherever it is declared.
- **A status that is any text.** Each way of working would have words of its own, and whoever picks up a job made by another could not tell what is open.
- **A run that takes a job up by reading it.** One that only looks at the parts of a job would be shown as doing them.
- **The children on the parent.** The same fact would stand in two files, and a request would have to change both.
- **Taking a `parent_job` away as the parent is deleted.** One request would change many files, and a crash could leave half of it.
- **Words of its own for where a job came from.** The address of a thread is one more thing to read for the work, so it is a reference.

## Notes

**Note.** That two updates which come at once are both kept, and that no run ever is told wrongly to go or to be over, is held by no case, since a case asks for one thing after another. It is measured apart, by runs that update a job and end while others read it.

**Note.** How a run ended is `unknown` where the daemon ended before it, and where the daemon has forgotten the end before the service heard of it. The second is held by no case: the daemon forgets an end after [1024 others](../../engine/FORGE-14/SPEC.md#a-run-as-it-is-told).

**Note.** That a `principal` may be missing is held by no case, since what is in a file is said only of its name.
