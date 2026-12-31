# FORGE-31: Schedules

Status: accepted
Supersedes: FORGE-23
Release: 0.19.0

## Summary

A schedule starts a workflow when a time comes, once or again and again. This spec says how one is made and how one is written in a file, when it fires, what becomes of a fire, and what is kept of it.

## Motivation

Whatever is to happen at a time has to be held by something that is there at that time. A run that slept until then would be lost with the daemon, and a clock outside Forge would start the workflow without knowing whether the one before still goes, whether it has fired already, or whether it still may.

A program makes a schedule as it needs one and takes it away again. What a person wants to happen each morning is another thing: it is there because it is written, beside the rest of what they set, and has to be gone once it is not. Made by a command, it would be in no file they read, and nothing would tell it from what a program left.

## Rules

### A schedule

A schedule is made by a request, or it is [written](#one-that-is-written).

| field | |
|---|---|
| `id` | its [id](#an-id). Left out, one is made |
| `workflow` | the [path](../FORGE-2/SPEC.md#the-path) of the workflow it starts |
| `spec` | in place of `workflow`, the [workflow itself](../FORGE-2/SPEC.md#a-workflow-without-a-file) |
| `every`, `at` with `days`, `once`, `after`, `timezone` | its [trigger](#a-trigger) |
| `inputs` | the inputs of each run, an object, empty where left out |
| `concurrency` | what a fire does while an earlier run goes: `queue`, `skip` or `replace`, `queue` where left out |

One that is made is kept from then until it is deleted or [launched for the only time](#firing), past the end of whoever made it and of the daemon. So is who made it.

### An id

An id is 1 to 250 characters, each an ASCII letter or digit, `.`, `_` or `-`, the first not `.`. Two ids that differ in nothing but the case of letters are one id. A schedule [written in a package](#one-that-is-written) has the name of the package and a `:` in front of such an id, the name told apart as it is written.

### A trigger

A schedule has exactly one of these:

| trigger | written | beside it | it fires |
|---|---|---|---|
| `every` | a duration | | again and again, the duration apart |
| `at` | `HH:mm`, from `00:00` to `23:59` | `timezone`, and `days` or not | at that time of each day, or of the days in `days` |
| `once` | `yyyy-MM-dd HH:mm:ss` | `timezone` | once, at that time |
| `after` | a duration | | once, the duration from now |

- A duration is a whole number of seconds above zero, or one or more tokens of such a number and a unit, `s`, `m`, `h` or `d`, which are added. It is told back as one token with the largest unit that divides it. It ends, counted from now, in the year 9999 or before.
- `timezone` is a name of the IANA time zone database, and is told back as it was written.
- `days` is a list of one or more of `mon`, `tue`, `wed`, `thu`, `fri`, `sat` and `sun`, in any case. It is told back in lower case and in the order of the week from `sun`.
- `after` becomes `once` as the schedule is made, in UTC, and is told back so.
- A time of day that a day passes over, as a clock is set ahead, is the first moment after the gap. One that comes twice, as a clock is set back, is the first of the two.
- A time that is `once` is ahead of now, is one its zone has, and is in the year 9999 or before.

Anything else is refused with `ProtocolError`.

### Making and changing one

`schedule.create` makes the schedule its fields give, enabled. It is answered with the `id`, the `workflow`, `<inline>` for a `spec`, the `trigger`, an object of its fields as they are told back, and for one that fires once `fire_at`, the [moment](../FORGE-19/SPEC.md#texts-and-moments). The workflow is refused as [`workflow.dispatch`](../FORGE-2/SPEC.md#starting-one) refuses it. An id that is taken is refused with `ProtocolError`. A request that is refused makes no schedule and leaves those there are as they were.

`schedule.set_enabled` makes the schedule of an `id` fire or not, as `enabled` says, and is answered with both. It holds past the end of the daemon.

`schedule.update` changes the schedule of an `id`: its trigger, its `inputs` and its `concurrency`, each as `schedule.create` takes it. It is answered as that is.

- What the request leaves out stays as it was, and so does whether the schedule is enabled. A trigger is changed as a whole: the fields given of one are all there is of the new one. So are the `inputs`.
- Where the trigger is another than before, the schedule counts from that moment. One that fires once and is still there after its time, as it was `denied`, fires again at the new one. Where the trigger is the same, the next slot stays as it was.
- A slot that has come is not changed, whether its fire waits or its run goes.
- One that an admin made and somebody else changes has whoever changed it as its `maker` from then on, so the [policy is asked](#firing) as it fires. Any other change leaves the maker.
- What a schedule starts makes it the schedule it is. A `workflow` or a `spec` is refused with `ProtocolError`, and so is a request that has nothing to change.

A request that is refused leaves the schedule as it was.

`schedule.delete` takes the schedule of an `id` away, and is answered with the `id` and `deleted`, `true`. What was kept of the schedule goes with it, so one made again under the id has not fired yet.

To enable a schedule that an admin made, or that is written, is an admin's alone, since the [policy is not asked](#firing) as it fires. Anybody else is refused that with `PolicyDenied`, whatever they are granted.

An `id` of no schedule is refused with `ProtocolError`. None of these touches a run the schedule has started: that goes on to its end.

### One that is written

A table `[schedule.<name>]` of the [configuration](../FORGE-28/SPEC.md#the-configuration), or of the `package.toml` of a [package](../FORGE-27/SPEC.md#the-folder), is a schedule for as long as it is written there. Its keys are `workflow`, `every`, `at`, `days`, `timezone`, `inputs` and `concurrency`, and take what the fields of these names do, a time in `inputs` as its text. One that fires once is not written, and neither is a `spec`. A table with another key, or with a value of another type, is refused as [any table of its file](../FORGE-28/SPEC.md#the-configuration) is.

| | in the configuration | in a package |
|---|---|---|
| its id | `<name>` | `<package>:<name>` |
| its `workflow` | the path of a workflow | the path of a workflow of the package, with the name of the package in front or without |
| when the table is read | as the daemon starts and at a [reload](../FORGE-28/SPEC.md#reading-it-again) | as the daemon starts |

- A table that reads and gives no schedule is [skipped](../FORGE-28/SPEC.md#backends) and told of: one whose name is no [id](#an-id), or is one id with that of another table beside it, one without a `workflow`, one with a trigger or a `concurrency` that `schedule.create` would refuse, and one of a package whose workflow is not the package's. The path is looked at as the schedule fires, and not before.
- It is enabled. `schedule.set_enabled` holds for it as for any other, past the end of the daemon and through a change of the table.
- It counts from when the daemon first read the table. Where its trigger is another than before, and where the table gives a schedule again after it gave none, it counts from when that was read, as one that is enabled again does. One whose name is written in letters of another case is the schedule it was. Any other change of the table leaves the next slot as it was.
- `schedule.update` and `schedule.delete` refuse it with `ProtocolError`, which says where it is written.
- Its id is taken. Where one that was made has the id already, the one that is written stands: the other does not fire, and is told of among the `failures`. It is back once the table is gone or is skipped, and counts from then.
- Once it is written no more it is gone, and what was kept of it as well.
- What was kept stays where the table is skipped, and where the package is [not there](../FORGE-27/SPEC.md#what-is-not-there) or turned off: whoever disabled the schedule finds it so when it is back. No schedule is made under the id of a table that is skipped, and one that was made before is back.

### Its file

One that is made is a file from then on, the `source` that [`schedule.list`](#listing) tells. The files are read as the daemon starts and at a [reload](../FORGE-28/SPEC.md#reading-it-again), and not between: until then a schedule is what it was, whatever becomes of its file, and a request that changes it writes the file as the schedule is.

- What the reading finds stands from then. A file that is there gives a schedule, and one that is gone takes its schedule away. Where the trigger is another than before, it counts from when that was read.
- One whose file does not read any more is told of among the `failures` and does not fire. What is kept of it stays, so once the file is mended and read it goes on as after a while in which the daemon was not there.
- One whose folder cannot be read stays as it was.

### Firing

A time at which a schedule is to fire is a slot. The first of `every` is the duration after the moment the schedule counts from, which is when it was made, or first read, and each later one is the duration after the slot before it.

- A slot fires at most once, whatever becomes of the daemon meanwhile.
- Slots that pass while the daemon is not there fire once, together, when it is there again.
- Slots that pass while the schedule is disabled do not fire. Enabled again, it counts from that moment, and one that fires once and whose time has passed does not fire any more.

As it fires, the schedule starts its workflow as it is then, with its inputs, as the principal [`system:schedule:<id>`](../FORGE-29/SPEC.md#principals). The [policy](../FORGE-29/SPEC.md#the-policy) is asked whether that principal may start it, but not where an admin made the schedule or where it is written. The run is told of as [started by](../FORGE-14/SPEC.md#what-a-caller-says-of-a-run) `{"kind": "schedule", "id": <id>}`. What comes of the slot is its outcome:

| outcome | |
|---|---|
| `launched` | the run is started. What becomes of it is not the schedule's to say |
| `skipped` | an earlier run went and the schedule skips |
| `denied` | nothing could be started, for the `reason` beside it |
| `unknown` | the daemon ended before it knew |

| `reason` | |
|---|---|
| `workflow_missing` | there is no file at the path |
| `workflow_invalid` | the file is no workflow, or the path is not [spelled](../FORGE-2/SPEC.md#the-path) as one |
| `spec_decode` | the `spec` is no workflow |
| `policy_denied` | the [policy](../FORGE-29/SPEC.md#the-policy) is asked, and does not grant it to the schedule |
| `run_cap_exceeded` | the daemon has as many runs as it takes |
| `daemon_shutting_down` | the daemon is ending |

Where a run the schedule started before still goes as a slot comes:

| `concurrency` | |
|---|---|
| `queue` | the new run begins when the one before has ended, in the order of the slots |
| `skip` | the slot starts nothing |
| `replace` | the one before is cancelled, and the new run begins when it has ended |

A fire that waits has the workflow and the maker it had as its slot came, and is no run until its turn does. Then the policy is asked, where it is asked of the schedule at all, and the limits are, and only then is the outcome of its slot known. Deleting, disabling or changing its schedule, or taking it out of its file, does not reach it. To the slot after it, it is the one before: where that one replaces it, its run is cancelled as it begins and does nothing.

A daemon that is [asked to end](../FORGE-28/SPEC.md#starting-and-ending) cancels the run a fire waits for, so its turn comes and it is `denied`. A fire whose turn has not come when the daemon is gone is lost.

What is kept of a schedule is kept of its last slot. Once a later one has come, that a run was started or refused for a slot is in the [log](../FORGE-14/SPEC.md#the-log) alone.

A schedule that fires once is gone once it was `launched`. One that was `denied` or `skipped`, or whose outcome is `unknown`, stays until it is deleted, so that somebody sees it.

### Listing

`schedule.list` answers the `schedules` in the order of their ids, the `failures` and the `flags`. Of each schedule:

| field | |
|---|---|
| `id`, `workflow`, `trigger`, `concurrency`, `inputs` | what it was made with, or a request, its file or its table says since |
| `enabled` | whether it fires |
| `source` | the file it is kept in, or the path of the one it is written in |
| `maker` | the [principal](../FORGE-29/SPEC.md#principals) that made it, or that [changed](#making-and-changing-one) an admin's, `system:admin` where it is written |
| `next_fire_at` | the next slot, left out where there is none |
| `last_attempt_at` | when it last fired, left out where it has not |
| `last_outcome`, `outcome_at`, `reason` | what came of that and when, and why where it was `denied`. Left out while it is not known yet |
| `spent` | of one that fires once: whether it has fired |

`failures` names, as of the last reading, each file of a schedule that does not read, or whose id another file or a written one has, by its `path`, and a folder that cannot be read as `<scan>`, with the `reason` and the `mtime`, when it was last changed. Such a schedule does not fire, and its id is not free. `flags` has for each schedule whose last outcome is `denied` the `kind` `schedule_denied`, the `schedule_id`, the `reason` and `outcome_at`.

## Interactions

Who may make and change a schedule is said by [FORGE-29](../FORGE-29/SPEC.md#the-policy). One that a run, a service or a runner made is granted what it starts apart from its maker, so a policy that grants the maker alone lets it be made and denies each fire.

## Alternatives considered

- **Firing each slot that passed.** A daemon that was away for a day would start a hundred runs of what is wanted once.
- **Firing again where the outcome is not known.** The run may have done its work, and a workflow that sends a letter would send it twice.
- **A schedule that fires as whoever made it.** A run would lend what it may do to something that outlives it.
- **Asking the policy of what an admin made or wrote.** Whoever writes the policy would write the same thing in two places, and would learn of the second as the first fire is denied.
- **Making the schedules of a file as the daemon starts.** One taken out of the file would go on firing, and one deleted by hand would be back after the next start.
- **Changing what a schedule starts.** It would keep the id and the record of another, and whoever may start the one workflow would hold a schedule of the other.
- **Writing one that fires once.** It would stand in the file after it has fired, and be another schedule with each change.
- **The one that was made standing before one written under its id.** What a person reads in their file would not be what happens.
- **Holding the inputs to the workflow as the schedule is made.** The file may be another by the time it fires, so the run has to fail for them in any case.

## Notes

**Note.** No case waits for a minute to come. So `at` and `days` are held by what they are told back as, and that times of day fall right over a change of the clock, that `every` counts each slot from the one before, and that several missed slots fire together are held by none. Nor are `unknown` of a schedule that fires once, for which the daemon would have to end between two writes, and a folder that cannot be read. A slot is seen a few seconds after it comes at the latest, which is the daemon's to decide.
