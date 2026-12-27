# FORGE-11: Jobs

Status: accepted
Superseded-By: SERVICE-7
Release: 0.15.0

## Summary

A job is a ticket for a piece of work, kept by the daemon past every run that has a hand in it. This spec says what is written on one, how it is changed by several at once, and what the daemon notes on it by itself.

## Motivation

Work that takes several agents, or one agent several times, has to be told of somewhere that none of them owns. A file they share would do until two of them write it at once, or until one ends without having said so. A service could keep it, and two workflows could share a ticket only where somebody runs that service, so it is [Forge's](../FORGE-1/SPEC.md#what-is-forges). The daemon can take each change by itself, and it knows when a run is over, whether or not the run lived to tell.

## Rules

### A job

| field | |
|---|---|
| `id` | an id, written as [that of a schedule](../FORGE-10/SPEC.md#an-id) is. No other job has it |
| `title` | what it is, a text that is not empty |
| `status` | how it stands, a text of whoever uses it. Forge sets none and reads none. Left out where nobody set one |
| `brief` | what is to be done, a text, empty where none was given |
| `refs` | what it refers to: objects of a `ref`, a text that is not empty, and its `note` or none |
| `plan` | its items: objects of an `id`, a whole number from 1 that no other item of the job has, a `desc`, a text that is not empty, and its `status` or none |
| `origin` | where it came from, an object Forge does not read, left out where none was given |
| `parent_job`, `children` | the job it is a part of, left out where there is none, and the ids of those that are parts of it |
| `comments` | in the order they came: objects of a `ts`, when, a `by`, who, and a `note` |
| `events` | in the order they came: [what the daemon noted](#what-the-daemon-notes) |
| `created_at`, `updated_at` | when it was made and last changed, each a [moment](../FORGE-13/SPEC.md#texts-and-moments) |
| `created_by`, `updated_by` | who did |

Who made a change is written as the `id` of the [token](../FORGE-9/SPEC.md#a-token) it was asked with. Two tokens of one principal are two authors, and a run is one, by its `run_id`.

### Making one

`job.create` takes `title`, and `id`, `status`, `brief`, `refs`, `plan`, `origin` and `parent_job` or not. An `id` left out is made. In `refs` a text stands for a reference without a note, and in `plan` for an item without a status. An item without an `id` is given the number after the highest there is, or 1, in the order of the list, once the numbers written are taken.

It is answered with the `id`, the `title`, and the `status` where there is one. The parent gets the job as its last child, and a comment that names it, and is changed by that.

An id that is taken, a number two items write or one below 1, and a parent that is not there are refused with `ProtocolError`. A request that is refused makes no job and leaves those there are as they were.

### Changing one

`job.update` changes what the request writes on the job of an `id`, and nothing else.

| field | |
|---|---|
| `note` | is added as a comment |
| `brief`, `status` | is set |
| `ref`, with `ref_note` | is added as a reference. Where the job has it, its note is set where one is given |
| `item`, with `item_desc` and `item_status` | the item of the number `item` is given what is written. Where there is none it is added, and has to be given its `item_desc` |

A field that goes with another is refused with `ProtocolError` without it. It is answered with the `id`, and the `status` where there is one. A request that is refused changes nothing. Of two that come at once neither undoes what the other wrote, unless both set one thing.

`job.delete` takes the job of an `id` away and is answered with the `id` and `deleted`, `true`. Its parent has it no longer as a child, and its children have no parent, which changes each of them.

An `id` of no job is refused with `ProtocolError`, by these and by `job.show`. A job whose file is there and does not read is refused with `JobStoreError`, and its id is not free.

### What the daemon notes

A run that goes takes up a job when it shows or updates it with its token. The daemon notes this among the `events`, once for each run, and notes when the run is over.

| `kind` | |
|---|---|
| `run_attached` | the run took the job up |
| `run_completed` | the run ended and was `ok` |
| `run_failed` | the run failed |
| `run_orphaned` | the daemon ended before the run did |

An event has its `kind`, its `ts`, the `run`, by the id the [run](../FORGE-2/SPEC.md#what-it-answers) goes by, and a `detail` for whoever reads it. Of a run that failed it is the failure. An event is no change: `updated_at` and `updated_by` stay.

A job is open while a run that took it up goes. To a run, what it took up itself does not count.

### Reading them

`job.show` answers the `job` of an `id`: its fields, `open`, and where it has children `children_detail`, for each its `id`, `title` and `status`, or `missing`, `true`, in place of the last two where there is no such job.

`job.list` answers the `jobs`, the one last updated first, and the `failures`: the `path` of each file of a job that does not read, the `reason`, and `mtime`, when it was last changed. Of each job there are the `id`, `title`, `updated_at` and `open`, and where the job has them the `status`, `parent_job`, `children`, `origin` and `last_event`, the `ts` and `kind` of its last event.

| field | the jobs that are listed |
|---|---|
| `status` | those of just that status |
| `origin_key`, with `origin_value` | those whose `origin` has the text under the key. Neither is taken alone |

## Interactions

Every token may do all of this to every job ([FORGE-9](../FORGE-9/SPEC.md#what-each-may-ask)). A job starts nothing, and a [run](../FORGE-2/SPEC.md) knows of none: that the two belong together is seen, and not said.

## Alternatives considered

- **A set of statuses.** Each way of working has its own, and the engine would have to be changed for a new one.
- **A job that names its workflow.** Several workflows have a hand in one job, and which they are is not known as it is made.
- **A change that replaces the whole job.** Of two that read it at once and write it back, the second would undo the first.

## Notes

**Note.** That two changes which come at once are both kept is held by no case, since a case asks for one thing after another. The words of the comment a parent gets are not held either.
