# Forge

Forge is a per-instance daemon that runs **workflows written as pure data**: shell work, LLM agent sessions, and dispatch from one workflow to another, driven by a small YAML-shaped language in which no string is ever secretly code.

It exists for one recurring situation: an operator (human or LLM runtime) who needs long-running, repeatable, observable automations ("review this diff adversarially", "consolidate memory nightly", "validate, retry, then report") and needs them to be *auditable artifacts*, not prompt spaghetti. A workflow here is a file you can read, validate before running, diff in review, and trust to mean exactly what it says.

- [Concepts](#concepts)
  - [Workflow](#workflow)
  - [Verbs](#verbs)
  - [Statements and expressions](#statements-and-expressions)
  - [Catch](#catch)
  - [Instance](#instance)
  - [Agent session](#agent-session)
- [Philosophy](#philosophy)
  - [Everything is data](#everything-is-data)
  - [Judge before the run](#judge-before-the-run)
  - [Failures are loud and classified](#failures-are-loud-and-classified)
  - [Boundaries are signatures](#boundaries-are-signatures)
  - [The language owns structure; Forge owns the world](#the-language-owns-structure-forge-owns-the-world)
- [A complete example](#a-complete-example)
- [Using it](#using-it)
- [What comes with it](#what-comes-with-it)
- [Documents](#documents)
- [Development](#development)

## Concepts

### Workflow

A workflow is one YAML file, a Warp program written in the notation of the Warp YAML front end. Its path is its identity: an absolute path as written, or one relative to the working directory. A run starts from its procedure `main`: its parameters are the workflow's inputs, what it returns is its result, and `failing` says what it may fail with.

```yaml
# bot/review.yaml
uses: [Forge]
procedures:
  main:
    description: Review a diff and answer with a verdict.
    access: public
    parameters:
      - target: { type: String, hint: the revision to diff against }
      - depth: { type: String, default: quick, hint: "quick or thorough" }
    returns: "Dictionary<String, Any>"
    failing: anything
    body:
      - let: diff
        value: { call: { procedure: shell, arguments: { command: [git, diff, { ref: target }] } } }
      - let: verdict
        value:
          call:
            procedure: invoke
            arguments:
              body:
                closure:
                  returns: String
                  result: { agent: { format: "Review this diff (${d} pass):\n${body}", with: { d: { ref: depth }, body: { ref: diff } } } }
    result: { dictionary: { verdict: { ref: verdict } } }
```

The daemon keeps no list of workflows: it reads a file when something names its path, and one that does not build is refused to whoever named it.

### Verbs

A workflow reaches the world with verbs (`shell`, `extract`, `dispatch`, `resource`, `locate`, `run`, `origin`, `invoke`, `agent`, `events`, `compact`, `send`), the procedures of Forge's library. It writes `uses: [Forge]` to use them. [Workflow.md](document/Workflow.md#the-verbs) says what each does.

### Statements and expressions

Everything else is the language's: `let` and `var`, conditionals, loops, fan-out, calls to the file's own procedures, and expressions. A bare string is always literal text, and `format` is closed over the bindings it declares under `with`. The [front end's README](https://github.com/wlsdms0122/warp-frontend-yaml) documents the notation.

### Catch

`try` runs a body and, when it fails with a declared failure, a `catch`, which reads the failure as a value: its `type`, `message` and `details`.

### Instance

Each named instance (`--instance dev`) is its own daemon with its own home, `~/.config/forge/<instance>`: the socket, `config.toml`, the policy, the logs, the workflows, and the state that outlives a restart. [Instance.md](document/Instance.md) starts one.

### Agent session

`invoke` opens one LLM session around a body, and each `agent` call in it is one turn, so a validate-and-retry loop *continues the same dialogue* instead of starting over, and the model remembers what it already produced. With a `session` name the dialogue outlives the run: the next `invoke` of that name goes on with it, also after a daemon restart, and those that come at once take turns.

What the agent may do is a name, its `permission`, and the instance's `config.toml` says what the name is on each backend. An `invoke` may bring handlers for the events of its session: to build its context whenever the dialogue is new or was compacted, and to stand before and after each tool the agent calls.

## Philosophy

### Everything is data

The classic failure mode of workflow engines is the string that becomes code: a template rendered into a template, an output spliced into a command, an interpolation that reaches further than anyone intended. Forge removes the class instead of guarding instances: no value is ever re-parsed into something live. A string is text. A reference is a `{ ref: }` object. The two interpolation surfaces that do exist (`format` templates and resource file bodies) are closed over the bindings they are handed.

The payoff is mechanical: `forge workflow check` reads workflow files the way the daemon does, with no daemon and no run, because the program's meaning is entirely in its text.

### Judge before the run

Unknown keys, a name nothing declares, a call that does not fit its procedure's signature, a type that does not hold, a failure the declaration does not admit: the front end, the load or the build refuses each when the file is read, before its run starts. There are no legacy spellings and no fallback reading. A workflow that runs is one that built; what remains for runtime is the world, not the text.

### Failures are loud and classified

Three things stay apart:

- **Absence**: null is a value, an Optional input is declared `T?`, and an input that must not be absent is declared `T`, so the build refuses handing it null.
- **Recoverable failure**: the world did not cooperate. A nonzero exit, a failed child run, an expired deadline, a text that does not hold what an extraction asks, an author's own `abort`. Each is declared under `failing`, and exactly this class is what a `catch` may take.
- **Fault**: what no declaration admits, a policy denial, cancellation, an extractor that does not parse. Never taken by a catch, so a catch cannot swallow a defect that happened to sit near a timeout.

### Boundaries are signatures

A workflow's parameters are its inputs. A caller hands them by name, an Optional one may be left out and is handed null, and a default is the declaration's, settled first in the body. What the procedure returns is its whole public surface. Another workflow is started with `dispatch`, which asks the daemon for an isolated run, with its own run id, policy principal and lifetime.

### The language owns structure; Forge owns the world

Warp is the language: statements, scopes, expressions, types, failures and control flow, with no I/O. Forge is a host of it: it lends a run the native verbs that touch the world (processes, agent sessions, resources, child runs, registered services) and writes its grammar over them as a library in the language's own notation, where the verbs' names, parameter names, defaults and closure types are decided. When a capability is missing, the question is never how to extend the grammar; it is which side owns the word.

## A complete example

Validate-and-retry with a bounded budget, the idiom that exercises most of the language. The session persists across rounds, so each fix continues the same dialogue:

```yaml
uses: [Forge]
procedures:
  main:
    description: Produce Block Kit JSON that passes validation, or give up loudly.
    access: public
    parameters: [ request: { type: String, hint: what the message says } ]
    returns: String
    failing: anything
    body:
      - let: blocks
        value:
          call:
            procedure: invoke
            arguments:
              model: claude
              body:
                closure:
                  returns: String
                  body:
                    - var: draft
                      type: String
                      value: { agent: { format: "Compose Block Kit JSON for: ${r}", with: { r: { ref: request } } } }
                    - var: valid
                      type: Bool
                      value: false
                    - var: rounds
                      type: Int
                      value: 0
                    - value:
                        loop:
                          while: { not: { ref: valid } }
                          body:
                            - set: rounds
                              value: { of: { ref: rounds }, plus: 1 }
                            - let: checked
                              value:
                                try:
                                  body:
                                    - value: { call: { procedure: shell, arguments: { command: [jq, -e, .], stdin: { ref: draft } } } }
                                    - set: valid
                                      value: true
                                  catch:
                                    - value:
                                        conditional:
                                          when: { of: { ref: rounds }, is: 3 }
                                          then: [ { value: { abort: no valid Block Kit after three rounds } } ]
                                    - set: draft
                                      value: { agent: { format: "That failed validation: ${e}. Fix it.", with: { e: { ref: 'checked.details["stderr"]' } } } }
                  result: { ref: draft }
    result: { ref: blocks }
```

Every piece is doing declared work: the session persists across retries, the failure crosses into `catch` as a value, the budget is explicit, its exhaustion is an `abort` the declaration admits, and nothing in the file could mean anything other than what it says.

## Using it

`open-package build` leaves `bin` and `lib` in `.build` (see [Development](#development)): `forge` and the services that [come with it](#what-comes-with-it), and the packages. Put `.build/bin` on `PATH`, or copy the two folders side by side to where they are to stay. `forge` finds the packages by its own place, a link to it followed, and without `lib` beside `bin` it runs with none. The `forge` CLI is the single surface: every consumer invokes `forge` as a subprocess, and clients speak JSON-RPC to the daemon's Unix socket underneath.

```sh
forge serve --instance dev           # the daemon (one per instance)
forge workflow describe <path>       # a workflow's description and inputs
forge workflow check <file>...       # read as the daemon reads, no daemon needed
forge workflow dispatch <path> --inputs '{"key": "value"}'
forge status
```

[Instance.md](document/Instance.md) goes through a first start, and what comes after it.

## What comes with it

Three services are built with Forge and carry its version. Each is a program of its own that registers as any service does. Each comes as a [package](document/Package.md) and runs in every instance that does not turn it off. Forge knows none of them, and none knows Forge beyond its CLI.

| Service | Holds | How to use it |
|---------|-------|----------|
| `inbox` | the questions programs ask a person, until the person answers from a terminal or a screen | [Inbox.md](document/Inbox.md) |
| `mailbox` | the letters agents leave each other, until someone takes them | [Mailbox.md](document/Mailbox.md) |
| `job` | the records of work that outlives the sessions that do it, until someone deletes them | [Job.md](document/Job.md) |

What belongs here, and why the two are two, is decided in [SERVICE-9](spec/service/SERVICE-9/SPEC.md).

`resource/package` holds the packages that come with Forge. A daemon finds them beside its binary, in `../lib/forge/package`, and there is nothing to copy or to declare. With the inbox come `inbox:leave.yaml`, which leaves a question for an agent's session, and `inbox:wake.yaml`, by which whoever answers wakes the session. With the mailbox comes `mailbox:tell.yaml`, which leaves a letter for an agent and wakes it. **Ember** is an agent to use as it is or to make your own of: it sleeps until a clock, a person, an answer or a letter wakes it, and asks a person what only a person can decide. How it lives is in the package `ember`, with the first agent to copy, and [Ember.md](document/Ember.md) says how to light it. The other folders of `resource/` hold two smaller agents that write to each other ([Mailbox.md](document/Mailbox.md#agents-that-write-to-each-other)).

## Documents

The documents say how to use Forge, and [spec/](spec/README.md) says what is decided about it: every rule, limit, field and failure. Where the two differ, the spec holds.

| Document | Covers |
|----------|--------|
| [Workflow.md](document/Workflow.md) | writing a workflow, from one file to an agent whose tools are watched, and the verbs |
| [Instance.md](document/Instance.md) | starting a daemon and looking after it: configuration, permissions, policy, schedules, services, and the commands |
| [Package.md](document/Package.md) | carrying workflows and services to another instance under one name |
| [Inbox.md](document/Inbox.md) | the `inbox` service: running it, answering, and asking from a workflow |
| [Ember.md](document/Ember.md) | the agent that comes with Forge: lighting it, and making others of it |
| [Mailbox.md](document/Mailbox.md) | the `mailbox` service: running it, and the workflows of agents that write to each other |
| [Job.md](document/Job.md) | the `job` service: running it, and working from a job |
| [spec/engine](spec/engine/FORGE-1/SPEC.md) | the engine: [the methods](spec/engine/FORGE-19/SPEC.md#methods) and [the commands](spec/engine/FORGE-30/SPEC.md#the-commands), each with the spec it is in |
| [spec/service](spec/service/SERVICE-9/SPEC.md) | the services and the workflows made for them |

## Development

The repository is an [open-package](https://github.com/wlsdms0122/open-package): `manifest.toml` names what it can run, and `open-package` with no command lists it.

```sh
open-package build           # the release as it is installed: .build/bin/forge, and what comes with it
open-package test            # unit and integration suites
open-package e2e             # build, then the release e2e gate on .build/bin/forge
open-package embed-library   # after editing a file in lib
open-package lint            # the style of the files this branch changes
```

`open-package lint` needs [plumb](https://github.com/wlsdms0122/plumb), its `plumb-diff` and the style it is linted by, `plumb-jsilver`, on `PATH`. What the repository tells it, which plugin it is judged with, where the sources stand and which way the tiers depend, is in `plumb.toml`. `plumb-diff fix develop --plugin "$(command -v plumb-jsilver)"` mends what plumb can mend in the same files.

The e2e gate, `test/run <forge binary>`, holds that binary, as it is laid out with the services beside it and the packages, to every case of the [specification](spec/README.md#conformance), and runs `test/round.py` beside them: what shows only over many tries or a process ended by force, what rests on how a file is written, and what a shipped workflow does that no spec rules. No model is called. It is the last gate before a binary ships.

`tool/instance.sh .build/bin python3 test/round.py <folder of the binaries> <work directory> [section ...]` runs the rounds alone, or the sections named. The path of the work directory has to be short, since a socket's path is limited to 103 characters.

`tool/instance.sh <folder of the binaries> [command ...]` runs a command, or opens a shell, in an empty home of its own, with that `forge` first of its `PATH`. Try a build there, by hand or by a script: a daemon you start is apart from the one you use, and is ended with the home. Moving `HOME` alone is not enough: an `XDG_CONFIG_HOME` or a `FORGE_SOCKET` you were given, as every run is given the second, still leads to your own daemon. The tool drops what it is given, and stops before the command where a daemon answers in the new home.

```sh
tool/instance.sh .build/bin /bin/sh -c 'forge serve & forge status --wait'
```

The version is `[package] version` in `manifest.toml`. The `PackageVersion` build plugin writes it into the binary at every build, so `forge --version`, `forge status` and `runtime.json` report the manifest's number, and so do `inbox --version` and `mailbox --version`.

The library is edited in `lib/Forge.yaml`. The binary carries a copy of it, `Library.swift`, which `tool/embed-library.sh` writes; run it after an edit. `ForgeVocabularyTests` holds the copy to the file, so an edit that was not embedded is a red test. The prompt Forge's compaction asks a conversation for its summary with is `lib/prompt/Compaction.prompt.md` and ships the same way, as `CompactionPrompt.swift`. A daemon reads its own from the file `[session] compaction_prompt` names.

```
manifest.toml   the open-package manifest: version, requirements, commands
package/        the Swift packages
  forge                      the engine and its command
    Sources/Forge            the host: daemon, shell, agent sessions, policy,
                             config, and the embedded copy of the library
    Sources/ForgeCLI         the `forge` command
  forge-service              the services, which depend on nothing of `forge`
    Sources/TerminalText     a text a program wrote, as a terminal may show it
    Sources/ForgeService     what the services do alike: registering, answering,
                             keeping a file, and knowing when a run is over
    Sources/Handover         what a call was given of what waited, so that it can
                             wait again
    Sources/Inbox, InboxCLI
                             the `inbox` service: what it decides, and its command
    Sources/Mailbox, MailboxCLI
                             the same of `mailbox`
    Sources/Job, JobCLI      the same of `job`
  package-version            the build plugin that hands the binaries of both
                             their version, and the tool that reads it
  conformance                asks the four binaries every case of the spec
lib/            what the binary carries a copy of
  Forge.yaml                 the library the verbs are written in
  warp                       the interfaces of its types and of the native verbs
                             it is written over
  prompt                     the prompt of Forge's compaction
resource/       what comes with Forge beside the binaries
  package                    the packages
  workflow                   to copy into an instance: two agents that write to
                             each other
  policy                     to copy as well: who may start those
tool/           build.sh (the binaries), test.sh (the suites), instance.sh (a
                home apart to try them in) and embed-library.sh (the library
                copy)
plumb.toml      what plumb is told of this repository
spec/           what is decided about Forge, as a series of specs
document/       how to write a workflow, run an instance, and use each service
                and Ember
test/           the release e2e gate, `test/run <binary>`, the rounds it runs
                beside the cases, and the agent both speak to
```
