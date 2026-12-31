# Writing a workflow

A workflow is a YAML file that says what to run, in which order, and what to make of the answers. Forge reads the file, builds it and runs it. This page goes from the smallest file to an agent whose tools are watched, one step at a time. Each example is a whole file that you can copy.

What is decided about each step is in the spec that its section links to. The notation itself, with its conditions, loops and expressions, is described by the [Warp YAML front end](https://github.com/wlsdms0122/warp-frontend-yaml). To run what you write you need a daemon, and [Instance.md](Instance.md) starts one.

## One file

A run starts from the procedure `main`. Its parameters are the inputs, and what it returns is the answer. Save this as `greet.yaml` in the working directory of the instance, which is `document/` in its home.

```yaml runnable
uses: [Forge]
procedures:
  main:
    description: Greets somebody.
    access: public
    parameters:
      - who: { type: String, default: world, hint: whom to greet }
    returns: String
    result: { format: "hello, ${who}", with: { who: { ref: who } } }
```

```sh
forge workflow check greet.yaml       # reads the file as the daemon does, without one
forge workflow describe greet.yaml    # the description and the inputs
forge workflow dispatch greet.yaml --inputs '{"who": "Forge"}'
```

`check` reads a path from where you stand, and the other two from the working directory. A string is always text. To put a value into one, write `format` and name the value under `with`, and to use a value as it is, write `{ ref: name }`. The rules of a file, its inputs and its answer are [FORGE-2](../spec/engine/FORGE-2/SPEC.md).

## Run a command and read its answer

`uses: [Forge]` gives the file the [verbs](#the-verbs), which reach what is outside the run. `shell` runs a command, written as a list of its words, and returns what the command printed. `extract` picks named values out of a text.

```yaml runnable
uses: [Forge]
procedures:
  main:
    access: public
    returns: String
    failing: anything
    body:
      - let: status
        value: { call: { procedure: shell, arguments: { command: [forge, status, --json], timeout: 10 } } }
      - let: found
        value:
          call:
            procedure: extract
            arguments:
              text: { ref: status }
              outputs:
                dictionary:
                  version: $.daemon.version
                  seconds: { dictionary: { path: $.daemon.uptime_s, type: int, default: 0 } }
    result: { format: "${v}, up for ${s} seconds", with: { v: { ref: 'found["version"]' }, s: { ref: 'found["seconds"]' } } }
```

No shell reads the words, so a value put among them stays one word. Where you want a pipe, run `[sh, -c, ...]` and hand it values through `env`. An extractor finds its value by a `path` in JSON, a `regex` or a `line`. Both verbs are [FORGE-3](../spec/engine/FORGE-3/SPEC.md).

## Take a failure

A command that exits with anything but 0 fails its step, and the failure ends the run unless a `catch` takes it. Inside the `catch` the failure stands under the name of the `try`: its `type`, its `message` and its `details`.

```yaml runnable
uses: [Forge]
procedures:
  main:
    description: Names the branch of a folder, or says why there is none.
    access: public
    parameters: [ folder: String ]
    returns: String
    failing: anything
    body:
      - var: branch
        type: String
        value: ""
      - let: asked
        value:
          try:
            body:
              - set: branch
                value: { call: { procedure: shell, arguments: { command: [git, branch, --show-current], cwd: { ref: folder } } } }
            catch:
              - set: branch
                value: { format: "none: ${why}", with: { why: { ref: 'asked.details["stderr"]' } } }
    result: { ref: branch }
```

`failing` says what the procedure lets out. `anything` admits all, and a list of names holds you to those. To give up with words of your own, write `{ abort: the reason }`. A `catch` takes what went wrong in the work. What is wrong with the workflow or was refused by Forge ends the run past it. The failures are listed in [FORGE-3](../spec/engine/FORGE-3/SPEC.md#failing).

## Use other workflows and files

`resource` reads a file and fills in its `${name}` places, which keeps a long prompt out of the workflow. `dispatch` runs another workflow and returns its answer. The answer can be of any type, so say with `as` which one you expect.

```yaml runnable
uses: [Forge]
procedures:
  main:
    access: public
    parameters: [ who: String ]
    returns: String
    failing: anything
    body:
      - let: greeting
        value: { call: { procedure: dispatch, arguments: { path: greet.yaml, inputs: { dictionary: { who: { ref: who } } } } } }
    result:
      call:
        procedure: resource
        arguments:
          path: prompt/letter.md
          inputs: { dictionary: { text: { as: { of: { ref: greeting }, type: String } } } }
```

Here `prompt/letter.md` holds a text such as `${text}, and good night.` Both paths are under the working directory. The policy has to let this workflow start the other one, as [Instance.md](Instance.md#say-who-may-start-what) shows. A command of yours that needs the path of a file gets it from `locate`. All of these are [FORGE-16](../spec/engine/FORGE-16/SPEC.md).

## Speak with an agent

`invoke` opens a session with an agent, and each `agent` in its body is a turn of that session. The turns are one conversation, so the second can build on the first.

```yaml runnable
uses: [Forge]
procedures:
  main:
    description: Has an agent look at a folder and say the one thing to mend first.
    access: public
    parameters: [ folder: String ]
    returns: String
    failing: anything
    result:
      call:
        procedure: invoke
        arguments:
          model: claude
          permission: read
          cwd: { ref: folder }
          body:
            closure:
              returns: String
              body:
                - let: problems
                  value: { agent: Read the code here and list what is wrong with it. }
              result: { agent: Which of these would you mend first? Answer in one sentence. }
```

- `model` is a backend of the instance, or a backend and a model of it, as `claude:opus`.
- `effort` says how deeply the model thinks, in the backend's own words, and is handed over as written.
- `permission` names what the agent may do. `read`, `write` and `full` are there from the start, and [Instance.md](Instance.md#choose-backends-and-permissions) says how to make others.
- `attachments` of an `agent` are paths of images and other files that go with the prompt.
- The text of an `agent` goes to the backend as it is written, and the backend may have a use for it: `claude` reads in the file of an `@/path/to/file`, runs a `/command` at the beginning, and leaves the conversation for an empty one at `/clear`. In the first turn after a compaction of Forge's own (`builtin`) the summary stands before the text, so a command there is not run. Where the text holds what somebody else wrote, [the permission](Instance.md#choose-backends-and-permissions) is what keeps the agent from a file.

Sessions and turns are [FORGE-35](../spec/engine/FORGE-35/SPEC.md).

## Go on with a conversation

Give the session a name, and the next run that uses the name goes on with the same conversation, also after the daemon was restarted.

```yaml runnable
uses: [Forge]
procedures:
  main:
    access: public
    parameters: [ topic: String, message: String ]
    returns: String
    failing: anything
    result:
      call:
        procedure: invoke
        arguments:
          model: claude
          session: { case: { named: { name: { format: "chat/${topic}", with: { topic: { ref: topic } } } } } }
          compact: { case: { limit: { tokens: 200000 } } }
          body: { closure: { returns: String, result: { agent: { ref: message } } } }
```

An invoke's `model`, `effort`, `permission`, `compact` and `compact_mode` are the desired settings for that session: leaving one out keeps what the session already has (except that `effort` resets when changing provider), and changing one updates the session in place when the backend can continue or renews the conversation with a summary when it cannot. A model reads a long conversation it goes on with anew, for what a backend keeps of one is for the model that read it: to spare that, call `compact` in an invoke that leaves `model` out, and name the new one in the next. Runs that use one name at once take turns. A conversation grows and each turn pays for all of it, so give it a size past which it is summed up, here or for the whole instance, or call `compact` where a body has reached a good place for it. Named sessions are [FORGE-35](../spec/engine/FORGE-35/SPEC.md#which-session), and their compaction and renewal are [FORGE-34](../spec/engine/FORGE-34/SPEC.md).

## Handle the events of a session

An `invoke` takes handlers under `on`. `context_start` is where an agent is told what it always has to know: it runs when the conversation is new or was emptied and again after each compaction, so you never ask which it is. `tool_start` stands before each tool the agent calls and may deny it.

```yaml runnable
uses: [Forge]
procedures:
  main:
    description: A chat with an agent that knows the house rules and does not search the web.
    access: public
    parameters: [ message: String ]
    returns: String
    failing: anything
    result:
      call:
        procedure: invoke
        arguments:
          model: claude
          session: { case: { named: { name: house } } }
          on:
            call:
              procedure: events
              arguments:
                context_start:
                  closure:
                    body: [ { let: told, value: { agent: Read RULES.md and keep to it from now on. } } ]
                tool_start:
                  closure:
                    parameters: [ use: Forge.ToolUse ]
                    returns: Forge.ToolDecision?
                    body:
                      - value:
                          conditional:
                            when: { of: { ref: use.name }, is: WebSearch }
                            then: [ { value: { return: { case: { deny: { reason: What you need is in this folder. } } } } } ]
                    result: null
          body: { closure: { returns: String, result: { agent: { ref: message } } } }
```

A `tool_start` that returns null leaves the call to the permission. `tool_end` may return a text, which the agent reads before it goes on. `turn_start` and `turn_end` stand around every turn of the body. A handler that fails fails its turn, so put a `try` around what may go wrong. [Inbox.md](Inbox.md#ask-from-a-workflow) has a handler that asks a person before each command. Every event, and what its handler is handed, is in [FORGE-33](../spec/engine/FORGE-33/SPEC.md).

## Send to a service

A service is a program that stays, such as one that holds a line to a chat. `send` hands it an object and returns its answer.

```yaml runnable
uses: [Forge]
procedures:
  main:
    access: public
    parameters: [ to: String, text: String ]
    returns: Any
    failing: anything
    result:
      call:
        procedure: send
        arguments:
          service: mailbox
          payload: { dictionary: { send: { dictionary: { to: { ref: to }, text: { ref: text } } } } }
          timeout: 10
```

What a payload may say is the service's to decide, and `forge service describe mailbox` prints it. Three services come with Forge, the [inbox](Inbox.md), the [mailbox](Mailbox.md) and [`job`](Job.md), and [Instance.md](Instance.md#run-a-service) says how to run one. Messages and their answers are [FORGE-26](../spec/engine/FORGE-26/SPEC.md).

## Do several things at once

`Standard.Concurrent.allKeyed` runs closures beside one another and returns their answers under their names. Each piece opens a session of its own.

```yaml runnable
uses: [Forge]
procedures:
  main:
    access: public
    parameters: [ text: String ]
    returns: Any
    failing: anything
    result:
      call:
        procedure: Standard.Concurrent.allKeyed
        arguments:
          - dictionary:
              facts: { closure: { returns: String, result: { call: { procedure: ask, arguments: { question: Which facts are wrong?, text: { ref: text } } } } } }
              style: { closure: { returns: String, result: { call: { procedure: ask, arguments: { question: Which sentences are hard to read?, text: { ref: text } } } } } }
  ask:
    isolated: true
    parameters: [ question: String, text: String ]
    returns: String
    failing: anything
    result:
      call:
        procedure: invoke
        arguments:
          model: claude
          permission: read
          body: { closure: { returns: String, result: { agent: { format: "${q}\n\n${t}", with: { q: { ref: question }, t: { ref: text } } } } } }
```

Commands and turns share the slots of the instance, so more pieces than there are slots wait for one another. How many there are, and who waits, is [FORGE-14](../spec/engine/FORGE-14/SPEC.md#limits).

## The verbs

| verb | what it does | spec |
|---|---|---|
| `shell` | runs a command and returns what it printed | [FORGE-3](../spec/engine/FORGE-3/SPEC.md#running-a-command) |
| `extract` | picks named values out of a text | [FORGE-3](../spec/engine/FORGE-3/SPEC.md#reading-values-out-of-a-text) |
| `dispatch` | runs another workflow and returns its answer | [FORGE-16](../spec/engine/FORGE-16/SPEC.md#running-another-workflow) |
| `resource` | reads a file and fills in its places | [FORGE-16](../spec/engine/FORGE-16/SPEC.md#a-file-of-the-workflows) |
| `locate` | returns the absolute path of a file | [FORGE-16](../spec/engine/FORGE-16/SPEC.md#a-file-of-the-workflows) |
| `run` | tells the id of this run and of the first of its chain | [FORGE-16](../spec/engine/FORGE-16/SPEC.md#which-run-this-is) |
| `origin` | tells what started this run | [FORGE-16](../spec/engine/FORGE-16/SPEC.md#which-run-this-is) |
| `invoke` | opens a session with an agent around a body | [FORGE-35](../spec/engine/FORGE-35/SPEC.md#opening-a-session) |
| `agent` | sends the session a turn and returns the answer | [FORGE-35](../spec/engine/FORGE-35/SPEC.md#a-turn) |
| `events` | makes the handlers an `invoke` takes under `on` | [FORGE-33](../spec/engine/FORGE-33/SPEC.md#events) |
| `compact` | sums up the conversation of the session | [FORGE-34](../spec/engine/FORGE-34/SPEC.md#asking-for-it) |
| `send` | hands an object to a service and returns its answer | [FORGE-26](../spec/engine/FORGE-26/SPEC.md#sending) |
