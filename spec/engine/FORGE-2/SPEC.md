# FORGE-2: A workflow and its run

Status: accepted
Release: 0.15.0

## Summary

A workflow is a file that holds a program, named by its path. This spec says when a file is a workflow, what a workflow is handed as it starts and what its run answers, and how a workflow is described to whoever wants to start it.

## Motivation

A schedule, a policy, a person at the command line and another workflow all have to name the same work, start it with values they hold as JSON, and read what became of it. Were a workflow's name a thing apart from its file, two files could claim one name, and what a policy grants would depend on which was read last. Were the values not held to what the workflow declares, a run would fail halfway on an input that was wrong before it began. A program that makes up a workflow as it goes should not have to leave a file behind to run it, and whoever starts one by hand has to learn what it takes without reading the program.

## Rules

### The file

A workflow is a file in the notation of the [Warp YAML front end](https://github.com/wlsdms0122/warp-frontend-yaml) that holds one [Warp](https://github.com/wlsdms0122/warp-runtime-swift) program. What the file may write is theirs to say. Of Forge's asking is this:

- The file declares a procedure `main` with `access: public`. A run starts from it. Other procedures of the file are `main`'s to call.
- The file is read using the module `Forge` where it writes `uses: [Forge]`, and may use `Forge` and the standard modules of the language. Any other module it can reach is the implementation's, and no workflow rests on one.

A file that does not load, has no public `main` or does not build is no workflow. Whoever asks for it is refused with `WorkflowValidationError`, and nothing of it runs. A path with no file behind it is refused with `WorkflowNotFound`.

A file is read when something names its path, as it is then. Forge keeps no list of workflows.

### The path

A workflow is identified by its path as it is written, and one that a workflow of a [package](../FORGE-27/SPEC.md) names without the name of a package by the [address](../FORGE-27/SPEC.md#a-path-without-a-name) that stands for. An absolute path names that file, one with a `:` in its first part is [an address](../FORGE-27/SPEC.md#an-address) and names a file of a package, and any other names the file under the working directory. A path is one or more parts with a `/` between two, and an absolute one has a `/` before the first. No part is empty, `.` or `..`. Any other spelling is refused with `ResourceError`, and so is `<inline>`.

**Note.** What a policy grants is matched against the path as written, so a file must not be reachable under a second spelling.

### A workflow without a file

Where a workflow is asked for by `path`, it may be given whole under `spec` in its place: one procedure, written as a JSON object of the same notation, without a name and without `procedures` around it. It is read, built and refused as the `main` of a file that uses `Forge` is, and `access` is `public` whether or not it is written. It goes by `<inline>` wherever a path would stand.

A request that gives both `path` and `spec`, or neither, and a `spec` that is no object, is refused with `ProtocolError`.

### What it is handed

The inputs of a workflow are the parameters of `main`, handed by name as a JSON object.

| the parameter | the input left out or null | the input handed |
|---|---|---|
| with a `default`, of an optional type or not | the default | a `T` |
| of an optional type, `T?` | null | a `T` |
| any other | the run fails | a `T` |

A value is handed in the form [it is answered in](#what-it-answers), and is read as the type that is declared for it: a struct and a case of an enum with exactly the fields declared, a key of a dictionary from its text, and a number as an `Int` or a `Double`. A number that is not whole is no `Int`. Where `Any` is declared the JSON is read as [a value of it](../FORGE-3/SPEC.md#what-a-value-becomes) is, and an object is a dictionary. A name `main` does not declare, a value of another type, and an input that is missing fail the run with `InputValidationError`, before any statement of it runs.

### What it answers

A run ends in one of two ways, told as the `status` of its result:

| `status` | beside it |
|---|---|
| `ok` | `output`, the value `main` returned |
| `failed` | `error`, the failure |

A result has the `run_id` of the run, its `path` and the milliseconds it took as `duration_ms` as well. An `error` is a `type`, by which a program tells one failure from another, and a `message` for whoever reads it.

A failure the language names, one that a workflow aborts with among them, has that name as its `type`. A failure of Forge has the type of the spec that states it. A failure neither names is `InternalError`.

A returned value is written as JSON:

| the value | as JSON |
|---|---|
| null, a bool, a string | itself |
| an `Int`, a `Double` | a number |
| an array | an array |
| a dictionary | an object, each key spelled as text |
| a struct | an object of its fields |
| a value of an enum whose case carries nothing | the name of the case, a string |
| a value of an enum whose case carries fields | an object with one field, which has the name of the case and holds an object of the fields it carries |
| bytes | an array of numbers |

A value that holds a procedure, or a dictionary two of whose keys are spelled as one text, has no such form, and a run that returns one fails with `UnwritableValue`.

### Starting one

`workflow.dispatch` starts a run and answers when it has ended.

| field | |
|---|---|
| `path` or `spec` | the workflow |
| `inputs` | the inputs, none where left out |
| `async` | `true` to be answered as the run is taken, `false` where left out |

That a run failed is no failure of the request: the answer is the run's result. An asynchronous request is answered with the `run_id`, the `path` and the `status` `running`, once the run is certain to start. What would keep it from starting refuses the request instead.

### Describing one

`workflow.describe` answers what a workflow at a `path` is, and starts nothing.

| field | |
|---|---|
| `path` | as it was asked |
| `description` | what the file writes under `main`'s `description`, left out where it writes none |
| `inputs` | an object with an entry for each parameter, `{}` where there is none: its `type`, as the language spells it, and its `hint` where the file writes one |
| `returns` | the type `main` returns, as the language spells it |

An input with a `default` is described by its optional type, as one that may be left out.

## Interactions

A `path` and a `<inline>` are what a principal is granted, and a run acts as the workflow it runs. [FORGE-1](../FORGE-1/SPEC.md#what-is-forges) counts both among what is Forge's.

## Alternatives considered

- **A name written in the file.** Two files can write one name, and moving a file would leave the name behind while whatever reads files by path has lost it.
- **A register of workflows, filled as the daemon starts.** A file that is wrong would be found by whoever starts the daemon and not by whoever names the file, and a file written since would not be there.
- **A value of an enum as the object of its fields alone.** Two cases that carry the same would be written as one, and every case that carries nothing as `{}`.
- **Refusing a request whose run fails.** Whoever asked could not tell a run that did its work badly from a daemon that did not take it.
- **Handing a wrong input on as it is.** The run would fail at the first statement that reads it, after the statements before it have done theirs.

## Notes

**Note.** The time a run takes and the text of a `message` are held by no case.
