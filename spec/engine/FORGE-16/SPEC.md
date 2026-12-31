# FORGE-16: Other workflows, and files

Status: accepted
Supersedes: FORGE-4
Release: 0.16.0

## Summary

A run starts other workflows and reads the files that lie beside its own. This spec says what `dispatch` makes of a workflow and what its failure is to the run that waits for it, what a run knows of its own beginning, how a file becomes a text or a path, and how the files of the working directory are read from outside.

## Motivation

A workflow that is given one thing to do is written, granted and watched by itself, and a larger work is several of them. A workflow could start another through a command and read its answer as text. It would then have to tell from words whether the other did its work badly, was never let run or was stopped by a person, and those call for different things: another try, a grant, and nothing at all. A prompt or a script that a workflow needs is a file of its author's too, and it has to be found wherever the instance keeps its files. A screen that shows those files need not stand on the same machine, and a program that starts runs for something Forge does not know has to be able to say for what, or the run could not tell.

## Rules

### Running another workflow

`dispatch` runs the workflow at a path, waits for its end and answers with the value it returned.

| parameter | type | left out | |
|---|---|---|---|
| `path` | `String` | has to be handed | [the path](../FORGE-2/SPEC.md#the-path) of the workflow |
| `inputs` | `Dictionary<String, Any>` | none | [its inputs](../FORGE-2/SPEC.md#what-it-is-handed) by name |
| `timeout` | `Double?` | no limit | [the seconds it may take](../FORGE-3/SPEC.md#a-timeout), waits of its own among them |

The run it starts is the child of the run that calls it. A child is a run of its own: it is granted to the workflow that starts it and acts as [its own](../FORGE-29/SPEC.md), it counts among [the runs there may be](../FORGE-14/SPEC.md#limits), and it has a `run_id`. It ends no later than its parent. A parent that ends, is cancelled or whose `timeout` has passed has its child cancelled.

The inputs and the answer are values of the language and are not written as JSON on the way. A struct arrives as that struct, and an `Int` handed where a `Double` is declared is of another type. The answer is an `Any`, which a cast reads. A child that returns a value [without a form in JSON](../FORGE-2/SPEC.md#what-it-answers) fails as any run does.

What becomes of the child is told to the parent as one of these.

| the child | the step fails with | a `catch` reads |
|---|---|---|
| failed at its work | `ChildRunFailed` | `child_run_failed` |
| failed with anything else | `ChildRunFaulted` | not taken |
| was cancelled | `ChildRunCancelled` | not taken |
| took longer than `timeout` | `timeout` | `timeout`, with `seconds` |
| was refused before it was a run | the type of the refusal | not taken |

A child failed at its work where what went wrong lies outside Forge, in what was run or in what it reached. That is every failure a `catch` in the child could have taken, `ChildRunFailed` of a child of its own among them, and a turn whose backend gave no answer: `BackendUnavailable`, `BackendTimeout`, `IncompleteCompletion` and `MalformedOutput`. A `BackendProtocolViolation` is not among them, since Forge and the backend then no longer understand each other and another try would hide it. What Forge refused the child is none of its work, a workflow that is not there and a run there is no room for among it. So a defect stays one through each parent. The `message` of the first two holds the type the child failed with.

### Which run this is

`run` answers with a `Forge.Run`, and `origin` with a `Forge.Origin`.

| struct | field | |
|---|---|---|
| `Forge.Run` | `run_id: String` | the run |
| | `root_id: String` | the run at the head of the chain that led to it: the `root_id` of the run that started it, and its own `run_id` where no run did |
| `Forge.Origin` | `kind: String` | what started the run |
| | `id: String?` | which one |

| started by | `kind` | `id` |
|---|---|---|
| a request | `rpc` | null |
| [a schedule](../FORGE-31/SPEC.md) | `schedule` | the id of the schedule |
| a run, by `dispatch` or by a request with the token of the run | `workflow` | the `run_id` of that run |

A request may [say for what it starts a run](../FORGE-14/SPEC.md#what-a-caller-says-of-a-run), and `origin` and `root_id` then answer what it said.

### A file of the workflow's

`resource` reads a file as a text and fills in what it leaves open. `locate` answers with the absolute path of a file and does not read it.

| verb | parameter | type | left out | |
|---|---|---|---|---|
| `resource` | `path` | `String` | has to be handed | the path of the file |
| | `inputs` | `Dictionary<String, Any>` | none | what the names in the file stand for |
| `locate` | `path` | `String` | has to be handed | the path of the file |

A path is spelled and read as [that of a workflow](../FORGE-2/SPEC.md#the-path) is. What is there is a file, itself or through a link, and a folder is none.

The text of the file is UTF-8, and stands in the answer as it is but for these:

| in the file | in the answer |
|---|---|
| `${name}` | the input of the name, which is all that stands between the braces |
| `$${` | `${` |

An input is written as the language's `text` writes it: a string as its characters, and null as `null`. What an input brings in is not read again, and an input the file does not name is passed over.

A path that is not spelled as one, a file that is not there or is no text, a name that no input has and a `${` that is never closed fail the step with `ResourceError`, which no `catch` takes.

### The files of the working directory

What stands under the working directory can be listed and read by [whoever may ask](../FORGE-29/SPEC.md#what-each-may-ask), and nothing outside it can. A file is named by its path under the directory. It is not handed out where a part of that path begins with a `.`, where the first part holds a `:` and so is [an address](../FORGE-27/SPEC.md#an-address), or where a link on the way leads out of the directory.

`resource.list` answers with `resources`, a list in the order of the code points of the paths. It holds every such file but those below a link to a folder.

| field | |
|---|---|
| `path` | the path under the working directory |
| `size` | the bytes the file holds |
| `mtime` | [when](../FORGE-19/SPEC.md#texts-and-moments) it was last written, to the second |

`resource.read` answers with what one file holds.

| field of the request | |
|---|---|
| `path` | the path under the working directory |
| `maximum_bytes` | the most the answer holds of the file, a positive integer, and 65536 where left out |

| field of the answer | |
|---|---|
| `path` | as it was asked |
| `body` | the text of the file. Where the file holds more than `maximum_bytes`, as many whole [characters](../FORGE-19/SPEC.md#texts-and-moments) from its beginning as fit in them |
| `size` | the bytes the file holds |
| `truncated` | whether `body` is less than the file |

A path that is absolute, that is no spelling of a path, that leads to a file that is not handed out or to none, and a file that is no text are refused with `ResourceError`. A request without a `path`, and a `maximum_bytes` that is anything but a positive integer, are refused with `ProtocolError`.

## Interactions

A `dispatch` holds [no slot](../FORGE-3/SPEC.md#steps-and-slots) while it waits. The session a child finds around it where its parent calls `dispatch` inside an `invoke` is [FORGE-21](../FORGE-21/SPEC.md)'s.

## Alternatives considered

- **Every failure of a child as one a `catch` takes.** A `catch` written for work that may go wrong would pass over a workflow that is broken, or one that was never granted, as if it had tried.
- **Only what a `catch` in the child could have taken.** A child whose model could not be reached would end every parent, though nothing in either workflow is wrong and another try may do.
- **A child that outlives its parent.** Nobody would read its answer. A request that is asynchronous starts a run that goes on by itself.
- **The inputs of a child through JSON.** What has no form in JSON could not be handed on, and a struct would arrive as a dictionary.
- **A word in `body` that says the rest was cut.** `truncated` says it, and a program that reads `body` would find in it what the file does not hold.
- **`content` for the path `resource` is handed.** `dispatch`, `locate` and `resource.read` say `path`, and one file handed to two verbs would go by two names. `content` also reads as what the file holds, and that is the answer of `resource`.
- **An empty text for a name no input has.** A prompt would be sent with a hole in it, and whoever wrote it would learn of it from the answer.

## Notes

**Note.** The absolute path `locate` answers with leads to the file, and which of two names a folder is reached by it takes is not said.
