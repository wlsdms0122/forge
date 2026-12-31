# FORGE-27: Packages

Status: accepted
Release: 0.19.0

## Summary

A package is a folder that carries workflows and services under one name, and an instance uses it from where it lies. This spec says what makes a folder a package, where packages are found and how one is turned off, how what is in one is named, and what a workflow in it may start.

## Motivation

A service and the workflows that speak with it are useful to more than whoever wrote them. Without a form for handing them on, each who takes them copies files into a folder of their own and tables into their configuration. A copy stays as it was on that day: a new version of what it came with changes nothing of it, and nobody is told. Where the copies have the names their author chose, they stand among the files of whoever took them, and the two can hide one another. A package is used where it lies, so it is as new as the folder is, and its name in front of what it carries keeps the two apart.

What comes with Forge can be handed on in the same form. A daemon has it from its first start, before anybody has written a configuration, and has the new version of it with the new version of Forge.

## Rules

### The folder

A package is a folder that holds a file `package.toml`, which declares it:

| key | takes | |
|---|---|---|
| `format` | the integer `1` | the form the folder is written in, this one |
| `name` | a text | what the package goes by |
| `[service.<name>]` | a service | [one the package brings](#its-services) |
| `[schedule.<name>]` | a schedule | [one the package brings](#its-schedules) |

What else the folder holds is the package's own, and nothing is told of it.

A name is written as [that of an instance](../FORGE-28/SPEC.md#the-instance-and-its-home) is, and `instance` is none. It is the one its author gave. Neither the folder it lies in nor whoever uses it gives it another.

**Note.** What a package carries names its own files, and so does whatever was written to use it. A second name would leave those behind. `instance` is kept for a way to name a file of the instance itself, which there is none of yet.

### Where packages are

The packages of a daemon are in one folder, and each folder in it is a package. A link in it is the folder it leads to as the daemon starts, every link on the way followed, and one that leads nowhere is a package without a `package.toml`. What is no folder, and what has a name that begins with a `.`, is passed over.

That folder is `[directory]` `package` of [the configuration](../FORGE-28/SPEC.md#the-configuration), or else the one that ships: `lib/forge/package` beside the folder the program is in. The program is where its file is, every link to it followed, as the daemon starts. A folder that is written, in the file or in the variable, has to be there, and is [told of](#what-is-not-there) where it is not. Where none ships, there is no package and nothing to tell.

Where two packages have one name, neither is there.

### Turning one off

A table `[package.<name>]` of the configuration has the key `enabled`, `true` where it is left out. With `false` the package is not there: none of its files is, and none of its services and schedules. A package that does not read goes by the name of its folder here, that of the link where it is one. It may be turned off, and so may one that is not there.

A table under a name that is none, one with another key and one with a value that is no bool refuse the configuration. So a package that does not read and lies in a folder whose name is none is not turned off, but mended or taken away.

### What is not there

What is wrong with a package keeps the daemon from nothing else. It is told as [a skipped table is](../FORGE-28/SPEC.md#backends), and so among the `reasons` of [how the daemon stands](../FORGE-28/SPEC.md#how-the-daemon-stands).

| what is wrong | what is not there | `table` |
|---|---|---|
| there is no `package.toml` in the folder, or it is not TOML | the package | `package.` and the name of the folder or the link |
| `format` or `name` is left out, or is not what the key takes | the package | `package.` and the name of the folder or the link |
| more than one package has the name | each of them | `package.<name>` |
| the configuration has a table for a package that is in no folder, and does not turn it off | the package | `package.<name>` |
| a key or a table there is no rule for | that key or table | `package.<name>` |
| a service that [is skipped](#its-services) | the service | `package.<name>` |
| a schedule that [is skipped](#its-schedules) | the schedule | `package.<name>` |
| there is no folder where one is written | every package | `directory.package` |

Of a package that is turned off nothing is told.

### An address

A file of a package is named by its address: the name of the package, a `:` and the path of the file under the folder `workflow` of the package. A relative path with a `:` in its first part is an address. It never names a file outside a package, whether or not there is one of the name.

The path in an address is spelled as [the path of a workflow](../FORGE-2/SPEC.md#the-path) is, and an address stands wherever such a path does: for a workflow, a file `resource` reads or `locate` finds, and an attachment. Where there is no package of the name, there is no file at the address, and whoever asks is refused as for any file that is not there, and is told whether the package is turned off.

An address stands for a `cwd` as well. What follows the `:` is then a path under that folder `workflow`, read as [any `cwd`](../FORGE-3/SPEC.md#running-a-command) is. `tool:` is the folder itself, and `tool:/part` is `tool:part`. Where there is a package of the name and no folder at the path, the step does what it does for any `cwd` that is not there. Where there is no package of the name, the step fails with `ResourceError` before anything of it runs.

**Note.** A folder that is not there may be made while a run goes, so a command in one is told as a command that could not be started. A package is there from the start or not at all.

### A path without a name

A relative path without a name in front that a step gives is under the folder of the workflow whose run the step is of: the folder `workflow` of the package for a workflow of a package, and the working directory for any other. So in a run of the package `tool` the path `part.yaml` is `tool:part.yaml`, wherever the text of it is from, an input among others, and is looked for nowhere else. This holds for the `path` of `dispatch`, `resource` and `locate`, for an attachment and for a `cwd`.

| what else has a path | where it is |
|---|---|
| a `cwd` that is left out | the working directory, for a workflow of a package as well |
| a program in a `command` | [under the folder the command runs in](../FORGE-3/SPEC.md#running-a-command), or in the `PATH` |
| a path in a request or given to a command of `forge`, whoever starts the command and wherever it runs | the working directory |

**Note.** A set of workflows that is moved into a package as it lies names its own files as before. What it names by a command, or teaches an agent to, is written with the name of the package in front.

### In an instance

The packages of a daemon are those it finds as it starts, with what each `package.toml` declares then. A reload changes none of that, and what was wrong with one of them then is told until the daemon starts again. Which of their services are there, and what is told of two that declare one, is [settled anew](#its-services) by each reload. The reload answers under `restart` with `package.<name>` where a start would find that package at another folder, find one more, find it no more, or find it turned off or on.

`daemon.status` has `package.<name>` for each package that is there, and its value is the folder. One that the configuration turns off has the value `(off)`, whether or not there is such a package.

A workflow of a package is identified by its address. So its run is `cli:<address>` to the policy, and a pattern matches the address as it is written: `tool:*` is every workflow of `tool`, and `part/*` is none of any. The same file named by its absolute path is a workflow of no package.

**Note.** A pattern that ends before a `/` or a `:` may reach further than it was meant to. `*` and `to*` match `tool:main.yaml`, and `cli:*` is every run, one of a package among them.

### Its services

A table `[service.<name>]` of `package.toml` declares a service as [one of the configuration](../FORGE-26/SPEC.md#services-the-daemon-looks-after) does, with the same keys and the same defaults. What is under the folder of the configuration there, a relative path of the program, `working_directory` or `log_file`, is under the folder of the package here. An argument of the program is handed to it as it is written. A table that would refuse the configuration, one with a key it does not have among them, and one without a `command` are skipped whole, each by itself.

The name of a service has no name in front of it, and one service goes by a name in an instance. That of the configuration is there, where its table is not skipped, and nothing is told of a package's that it stands before. Of those that packages declare, one is there where it is the only one. Where more than one package declares the name, none of them is there, and it is told of each.

A reload settles this again, between the configuration as it is then and the packages the daemon has: a service that is taken out of the configuration may leave its name to that of a package, or to two that are told of.

**Note.** Whoever finds two packages with one service chooses by turning one off or by writing the table they want. The folder a package lies in may be replaced or not be written to, so what a service keeps goes into the folder `FORGE_STATE` names.

### Its schedules

A table `[schedule.<name>]` of `package.toml` is a [schedule that is written](../FORGE-31/SPEC.md#one-that-is-written). It goes by `<package>:<name>`, and starts a workflow of the package and no other. A table that would refuse the configuration is skipped, as one that gives no schedule is, each by itself.

**Note.** Whoever wants none of it disables the schedule, which holds when the package is replaced by its next version, and which no run of the package undoes. The table may be out of their reach.

### What it may start

A run of a workflow of a package may start every workflow of the same package, and may do of its runs and schedules what one who may start it may. The policy is not asked. For everything else a run of a package is granted what [the policy](../FORGE-29/SPEC.md#the-policy) grants it and no more, and nothing outside a package but [an admin](../FORGE-29/SPEC.md#principals), and a schedule that one made or wrote, starts a workflow of it without a grant.

`policy.check` allows it as well, by the texts alone and whether or not there is such a package. `policy.list` answers what the files grant and no more.

A service a package declares is `service:<name>` as any other, and starts what the policy grants that name.

**Note.** Whoever may start one workflow of a package may have done whatever the package can do by itself, so a grant on one is trust in the package. A grant that is taken back keeps new runs from beginning there, and not what a run of the package that goes starts within it. Cancelling does.

## Interactions

[FORGE-2](../FORGE-2/SPEC.md#the-path) has an address as the third form of a path, [FORGE-29](../FORGE-29/SPEC.md#the-policy) says that the policy is not asked within a package, and [FORGE-28](../FORGE-28/SPEC.md#the-configuration) has the folder, the table and the `source` of a service that a package declares. `resource.list` and `resource.read` answer for [the working directory](../FORGE-16/SPEC.md#the-files-of-the-working-directory) alone. An agent that a run opens a session for speaks with the token of that run, so what it may start is what the workflow that opened the session may.

## Alternatives considered

- **Copying what ships into the folder of the instance.** A copy is as old as the day it was made, and nothing tells which of the two runs.
- **What ships being written in the program.** It would have a place no other package can have, and whoever wants it otherwise could neither read it nor put another in its place.
- **One path for both, the file of the instance before that of the package.** An old copy would hide a new file without a word, and a file somebody writes for themselves would take over what was granted to the package's.
- **A path without a name being the instance's in a package as well.** Every workflow would have to be rewritten as it goes into a package, and would then no longer run outside one.
- **Looking in the package first and then in the instance.** A file that somebody adds in one of the two would change what a workflow of the other starts.
- **A `cwd` that is left out being the folder of the package.** An agent opened without one would work in a folder that the next version replaces.
- **An address that begins with `@`.** In YAML a plain text does not begin with it, so a workflow or a policy that leaves out the quotes would not read as a whole.
- **The name of the folder as the name of the package.** Whoever renames the folder would break every call written for it.
- **Of two packages with one name, or with one service, the first by some order.** The order would decide what runs, and a package that is added could take over a name without a word.
- **A policy that a package brings along.** It would grant within the package, which is one rule for all, or beyond it, which is not the package's to say.
- **A service as `<package>:<name>`.** Whatever sends to a name would have to know who declared it, and one who puts a service of their own in its place would be left with two.
- **A package that does not read keeping the daemon from starting.** A folder that somebody else fills would decide whether an instance runs.
- **A package that a reload adds or takes away.** A run reads its files as it goes, and would read half of them from one place and half from another.

## Notes

**Note.** What no case holds: the packages that ship and a link to the program, since a case has no say in where the program lies. The tests of the engine hold them.
