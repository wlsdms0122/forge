# FORGE-3: The verbs, and the commands a run runs

Status: accepted
Release: 0.15.0

## Summary

A verb is a procedure by which a run reaches what is outside it. This spec says how a workflow writes one, when it counts as a step and holds a slot, and what the two verbs do on which most work rests: `shell`, which runs a command, and `extract`, which reads values out of what a command wrote.

## Motivation

A workflow is written once and run where its author is not looking. A command that was killed, one that was never there and one that ended badly have to be told apart by the program that ran it, and a command that is out of time has to be gone, with whatever it started. What a command wrote is text, and most programs that speak to one another write JSON. If each workflow read that text its own way, `yes`, `1` and `true` would be one answer in one workflow and three in the next.

## Rules

### Writing a verb

The verbs are the public procedures of the module `Forge`, which a file [uses by its name](../FORGE-2/SPEC.md#the-file). A verb is called as the notation calls any procedure: by its full name, `Forge.shell`, or its short one, `shell`, with its arguments by name in any order, or all of them by position. Where every parameter after the first may be left out, a mapping of the verb's name to its first argument is a call too.

```yaml
- let: listed
  value: { call: { procedure: shell, arguments: { command: [ls, -la], timeout: 30 } } }
- let: home
  value: { shell: [pwd] }
```

A parameter of an optional type is null where it is left out, and one with a default has its default where it is left out or null. Any other has to be handed. A call that names a parameter the verb does not have, leaves out one that has to be handed or hands a value of another type does not build.

| verb | what it reaches | const | holds a slot | spec |
|---|---|---|---|---|
| `shell` | a command | | yes | here |
| `extract` | nothing | yes | | here |
| `dispatch` | another workflow | | | [FORGE-16](../FORGE-16/SPEC.md#running-another-workflow) |
| `run`, `origin` | what the daemon knows of the run | | | [FORGE-16](../FORGE-16/SPEC.md#which-run-this-is) |
| `resource`, `locate` | a file | | | [FORGE-16](../FORGE-16/SPEC.md#a-file-of-the-workflows) |
| `invoke` | a session with an agent | | | [FORGE-35](../FORGE-35/SPEC.md) |
| `agent` | a turn of the agent | | yes | [FORGE-35](../FORGE-35/SPEC.md) |
| `events` | nothing | yes | | [FORGE-33](../FORGE-33/SPEC.md) |
| `compact` | the conversation of a session | | yes | [FORGE-34](../FORGE-34/SPEC.md) |
| `send` | a service | | | [FORGE-26](../FORGE-26/SPEC.md) |

A const verb may be called where the language asks for what is const, and no other verb may. Every verb but `events` is isolated, so the pieces of a fan-out may call them beside one another.

**Note.** `Forge` is written over a second module, `Native`, which has a procedure for each verb that takes every argument by position. A workflow has no need of it, and what it holds is the implementation's.

### Failing

A verb's failure is of one of two kinds. One that the verb declares under `failing` is what the work came to: a `catch` takes it, under the name the verb declares, with its details. Any other is a defect of the workflow or of what the daemon was asked, and it ends the run past every `catch`.

The `error` of a run that a failure ended has the failure's type, and its details as fields beside `type` and `message`.

| type | `catch` reads | details |
|---|---|---|
| `BackendNonzeroExit`, of a program that ended badly, a command or [an agent](../FORGE-35/SPEC.md#a-turn) | `nonzero_exit` | `exit_code`, `stderr`, `stdout` |
| `timeout` | `timeout` | `seconds`, the `timeout` that was handed |
| `OutputResolutionError` | `extract_refused` | none |
| `OutputDeclarationError` | not taken | none |

### Steps and slots

A step is a call of a verb that is not const, from its beginning to its answer or its failure. What is told of each is [FORGE-14](../FORGE-14/SPEC.md)'s.

A step holds a slot while a program or a model works for it: a `shell` while its command runs, and an `agent` and a `compact` while the backend does, except while a call of the turn waits for [its handler](../FORGE-33/SPEC.md#events-of-a-tool). The instance has as many slots as [`maximum_concurrent_steps`](../FORGE-28/SPEC.md#the-configuration) says, for all of its runs together. A step that finds none free waits, and a slot that comes free goes to the step that has waited longest. A step that waits is ended with its run as one that works is.

A verb that waits for the work of another holds no slot, so a run can wait for a child whatever the number of slots.

### A timeout

`shell`, `dispatch`, `invoke` and `send` take a `timeout` in seconds. A step that has not ended once they have passed fails with `timeout`, and what it started is ended. The seconds are counted from when the step begins, and those of a `shell` from when it has its slot. A `timeout` that is not positive has passed by then, and the step starts nothing.

### Running a command

`shell` runs a program and answers with what it wrote to its standard output, a `String`.

| parameter | type | left out | |
|---|---|---|---|
| `command` | `Array<String>` | has to be handed | the program and its arguments |
| `cwd` | `String?` | the working directory | the folder it runs in |
| `env` | `Dictionary<String, String>` | none | variables set over [those a child is given](../FORGE-28/SPEC.md#the-variables-a-child-is-given) |
| `stdin` | `String?` | nothing | the text it reads at its standard input, which ends after it |
| `timeout` | `Double?` | no limit | [the seconds it may take](#a-timeout) |

A program is named by a path where its name holds a `/`, under the folder the command runs in unless it is absolute. Any other name is looked for in the `PATH` the command is given. A `cwd` that is not absolute is under the working directory, or under [a package](../FORGE-27/SPEC.md#an-address) where it names one or a workflow of one writes it. It is a path as the system reads one, and `.` and `..` are parts of it.

The program is handed each argument, each variable and its standard input as they are written, and no shell reads them on the way.

What the command writes is read as UTF-8, and a part that is not is read as `U+FFFD`. Nothing is taken off its end.

The command is over when the process that was started is. What that process leaves running goes on without the run, and nobody reads what it writes.

### How a command ends

A command that exits with 0 has done its work. Any other end fails the step with `nonzero_exit`, whose details hold what was written until then.

| the end | `exit_code` |
|---|---|
| it exited with a status | the status |
| a signal ended it | 128 and the number of the signal |
| it could not be started | 127 |

A command cannot be started where nothing can be run under the name, where there is no folder at `cwd`, where `command` is empty, and where the system takes no such argument or variable, as it takes none that holds a null character. Whatever the reason, `stderr` says it.

A command that is out of time, or whose run is cancelled, is ended together with the processes it started, which are those still in its process group. One that left the group goes on. They are sent `SIGTERM`, and those still there 5 seconds later `SIGKILL`. The step ends once the command has.

### Reading values out of a text

`extract` reads named values out of a text and answers with them under their names, in a `Dictionary<String, Any>` that has the whole text under `_raw` as well.

| parameter | type | |
|---|---|---|
| `text` | `String` | the text |
| `outputs` | `Dictionary<String, Any>` | an extractor for each name |

An extractor is a dictionary that has one of `path`, `regex` and `line`, and may have a `type` and a `default`. A string is the extractor that has it as its `path`.

| field | takes | finds |
|---|---|---|
| `path` | a path, as below | the value at the path of the text read as JSON |
| `regex` | a regular expression of ICU, whose `^` and `$` stand at each line | the first capture group of the first match, or the match where the expression has no group |
| `line` | an integer | the line at that place, counted from 0, or from the end where it is negative |
| `type` | `string`, `int`, `float`, `bool` or `json`, and `string` where left out | |
| `default` | a value, or null | |

A line ends at a line feed, a carriage return, the two together, a vertical tab, a form feed, `U+0085`, `U+2028` or `U+2029`. The end of the text's last line begins no line of its own, so every text has a line 0.

A path is `$`, for the whole, and any number of parts after it. Blanks around it, and within its brackets, say nothing. A blank, here and below, is a character of Unicode's `White_Space`.

| part | stands on | finds |
|---|---|---|
| `.name` | an object | the field of the name: one or more characters, none a `.` or a `[` and the first no `*` |
| `[n]`, digits with a `-` before them or none | an array | the element at that place, counted from 0, or from the end where it is negative |
| `.*` | an object | the array of its values, in the order of the code points of their names |
| `[*]` | an array | the array |

`.name` and `.*` do not come right after `.*` or `[*]`, whose array has no fields.

What `outputs` gets wrong is the workflow's defect whatever the text is. An extractor of another form, a name `_raw`, a path or an expression that does not read and a `default` its `type` does not read are refused with `OutputDeclarationError`, before the text is read.

### What a value becomes

What an extractor finds is a value of JSON, at a `path`, or a text, with `regex` and `line`. Its `type` says what it becomes, and a cell without a value fails the step with `extract_refused`.

| found | `string` | `int` | `float` | `bool` | `json` |
|---|---|---|---|---|---|
| a text, of `regex` or `line` | itself | the `Int` it spells | the `Double` it spells | the `Bool` it spells | the value it writes as JSON |
| a JSON string | itself | the `Int` it spells | the `Double` it spells | the `Bool` it spells | itself |
| a number that is an `Int` | its digits | itself | the `Double` of it | `1` is true, `0` is false, any other | itself |
| any other number | the `Double` as the language spells it | | itself | | itself |
| `true`, `false` | `true`, `false` | | | itself | itself |
| an array, an object | its JSON, as below | | | | itself |

All of it is one rule: a value is what its text spells, and `json` alone looks at the value and not at its text. A number is an `Int` where it is whole and an `Int` holds it, however it is written, so `1.0` is `1`. A name that stands twice in an object has the first of its values, and a text with a number that no finite `Double` holds is not JSON.

| `type` | what spells one, blanks around it and the case of letters aside |
|---|---|
| `int` | a sign or none, and digits, that an `Int` holds |
| `float` | a sign or none, digits with a `.` before, after or among them or without one, and an exponent or none, that a `Double` holds as a finite number |
| `bool` | `true`, `yes` and `1`, or `false`, `no` and `0` |

The JSON of an array or an object has no blanks between its parts and escapes only what JSON has to. The fields of an object are in the order of the code points of their names.

Nothing is found where a path leads to nothing, where an expression matches nothing or its group took no part in the match, where there is no such line, and where the value is null. The value is then the `default`, which its `type` reads as it reads a value at a path, and which stays null where it is null. Without a `default` the step fails with `extract_refused`.

A text that is not JSON fails every `path` with `extract_refused`, and a `default` does not stand in for it.

## Interactions

What a workflow is built against and how a failure is told are [FORGE-2](../FORGE-2/SPEC.md)'s. A `shell` speaks to the daemon with the token of its run, which is given to it as to [any child](../FORGE-28/SPEC.md#the-variables-a-child-is-given).

## Alternatives considered

- **A command as one line that a shell reads.** What a workflow puts into the line would be read as part of the program. A workflow that wants a shell names one.
- **The folder the daemon was started in, where `cwd` is left out.** The same workflow over the same configuration would find other files when somebody starts the daemon from another place.
- **An end by a signal told as the signal's number.** A command that exits with 9 and one that is killed would be told the same way.
- **`true` as the `int` 1.** `float` refuses it, a `Bool` is no `Int` where a workflow is handed its inputs, and a field that changed from a count to a flag would be read on in silence.
- **A number spelled as the text wrote it.** `1.0`, `1.00` and `1e0` are one value to whoever writes JSON, and a program that reads and writes the JSON on the way changes the one into the other.
- **A `default` for a text that is not JSON.** A command that printed a complaint in place of its answer would pass for one that answered nothing.

## Notes

**Note.** A number of JSON that is no `Int` has the precision of a `Double`. An identifier of more digits than an `Int` holds keeps them only where it is written as a string.

**Note.** No case holds that the standard input of a command is empty where the daemon itself has something to read, since a daemon of a case has nothing. The number of `U+FFFD` a broken part becomes is held by no case either.
