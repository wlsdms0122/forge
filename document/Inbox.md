# inbox

`inbox` holds the questions programs ask a person, and hands the answer back to the one who asked. It is a service that comes with Forge: a workflow asks with `send`, and waits. A person answers from a screen or a terminal, whenever they come to it.

It does not know what a question is about. Whether to ask is up to the asker, and how a question looks is up to the screen. In between there is a text, some choices and an answer.

## Run it

`open-package build` leaves `inbox` beside `forge`, and it is to stay there: a daemon puts the folder of its own binary first on the `PATH` of what it starts, and so finds `inbox` by its name. Where `forge` is started through a link, that is the folder of the link, and `inbox` needs a link there too. It runs as a managed service, declared in the instance's `config.toml`:

```toml
[service.inbox]
command = ["inbox", "serve", "--file", "inbox.json"]
working_directory = "state"
```

`forge reload` starts it, and `forge service status` tells how it does. `--file` is where it keeps everything. The directory of the file has to exist, as `state` of an instance does, and each instance needs a file of its own.

- **It touches neither the socket nor a token.** `serve` runs `forge service register` as a child and speaks to it over standard input and output.
- **The other commands go through `forge service send`.** They take the instance and the token from `FORGE_INSTANCE` and `FORGE_ACCESS_TOKEN`, as `forge` does, run the `forge` that `FORGE_BIN` names, or the one on `PATH`, and exit with its status where the call fails.
- **A payload is an object of one key.** A key the service does not know is refused, and so is a request it cannot carry out: the `send` fails with `service_failed`, and the message says why. `forge service describe inbox` prints what it takes.
- **A change is on disk before anyone hears of it.** The file is replaced whole, so a crash leaves the old one or the new one. Where the file cannot be written, the service stops. Where it does not read, the service does not start and leaves it alone: mend it, or move it away to begin anew. One process keeps a file: a second `serve` on it says so and exits. It holds the lock on `<file>.lock`, an empty file that stays. The daemon gives up after a few tries, and `forge service run inbox` has it try again.

## Answer from a terminal

```console
$ inbox list
remembered
  release  git status  allow

closed
  90b1d6e2  12-25 03:12  Run a command?  unanswered
      | npm publish

open
  3f9a12bc  12-25 09:40  Run a command?
      | git push origin main
      allow: Allow
      deny: Deny
      group release
      from run r-5d1c2a
$ inbox answer 3f9a12bc allow
$ inbox answer 3f9a12bc deny --text "not on a Friday"
$ inbox answer 3f9a12bc allow --remember
```

`inbox list --json` prints the service's answer as it is. A control character in a question is shown as its number, so that a text cannot repaint the line it is on.

## Ask from a workflow

`permit` asks a person whether a command may run, and `main` has it asked before each command of an agent. The command itself is the `subject`, so an answer to remember stands for that very command and no other.

```yaml
uses: [Forge]
procedures:
  main:
    access: public
    parameters: [ prompt: String, session: String ]
    returns: String
    failing: anything
    result:
      call:
        procedure: invoke
        arguments:
          session: { case: { named: { name: { ref: session } } } }
          on:
            call:
              procedure: events
              arguments:
                tool_start:
                  closure:
                    parameters: [ use: Forge.ToolUse ]
                    returns: Forge.ToolDecision?
                    body:
                      - let: command
                        value: { unwrap: { of: { ref: use.command }, else: [ { value: { return: null } } ] } }
                    result: { call: { procedure: permit, arguments: { command: { ref: command }, group: { ref: session } } } }
          body: { closure: { returns: String, result: { agent: { ref: prompt } } } }
  permit:
    description: Ask a person whether a command may run. Where no one can be asked, it may not.
    isolated: true
    parameters: [ command: String, group: String ]
    returns: Forge.ToolDecision
    failing: anything
    body:
      - var: choice
        type: String
        value: deny
      - var: reason
        type: String
        value: denied by a person
      - let: asked
        value:
          try:
            body:
              - let: sent
                value:
                  call:
                    procedure: send
                    arguments:
                      service: inbox
                      payload:
                        dictionary:
                          ask:
                            dictionary:
                              title: Run a command?
                              body: { ref: command }
                              choices:
                                - { dictionary: { id: allow, title: Allow } }
                                - { dictionary: { id: deny, title: Deny } }
                              group: { ref: group }
                              subject: { ref: command }
              - let: answer
                value: { as: { of: { ref: sent }, type: "Dictionary<String, Any>" } }
              - set: choice
                value: { as: { of: { ref: 'answer["choice"]' }, type: String } }
              - let: text
                value: { unwrap: { of: { as?: { of: { ref: 'answer?["text"]' }, type: String } }, then: [ { set: reason, value: { ref: text } } ] } }
            catch:
              - set: reason
                value: { format: "no one could be asked: ${why}", with: { why: { ref: asked.message } } }
      - value:
          conditional:
            when: { of: { ref: choice }, is: allow }
            then: [ { value: { return: { case: allow } } } ]
    result: { case: { deny: { reason: { ref: reason } } } }
```

- The `catch` is there because a `tool_start` handler that fails fails the whole turn. With it, a command is denied while the inbox is down.
- A hook of `codex` has no answer that allows a call, and an `allow` fails its turn. On `codex` return `null` in its place, which leaves the call to the session's permission.
- `send` takes a `timeout`. Without one a question waits as long as its run does.

## What the inbox takes

| Payload | Answer |
|---|---|
| `{"ask": {title, body?, choices, group?, subject?}}` | once a person answers, `{choice?, text?, remembered}` |
| `{"list": {}}` | `{revision, open, closed, remembered}` |
| `{"wait": {revision}}` | what `list` answers, once the revision is another than the one given |
| `{"answer": {id, choice?, text?, remember?}}` | `{}` |
| `{"forget": {group, subject?}}` | `{}` |

`title` is one line. `choices` is an array of `{id, title}`. With choices, an answer names one of them by its `id` and may add a `text`. With an empty array, the answer is a `text`.

| | Fields |
|---|---|
| a question in `open` | `id`, `group?`, `title`, `body?`, `choices`, `subject?`, `from`, `asked_at` |
| a question in `closed` | those, `outcome` and `closed_at`. Where `outcome` is `answered`, also `answer`, `answered_from` and `remembered`. The other `outcome` is `unanswered`. |
| an answer in `remembered` | `group`, `subject`, `title`, `from`, `answer`, `answered_from`, `answered_at` |

`from` and `answered_from` are `{run_id, root_id?, origin}`, as Forge's envelope gives them. A caller outside every run has an empty `run_id` and no `root_id`.

A screen follows the inbox with `list` once, and then `wait` with the `revision` of the last answer, over and over.

## What to expect of the inbox

- **The first answer stands.** A later one is refused.
- **A run does not answer itself.** An `answer` or a `forget` is refused where its `root_id` is that of the run that asked, so neither the agent nor a run it dispatches settles the question. This does not tell a person from a program: a run of another tree may answer, and `answered_from` says which did. A run that may create a schedule can start such a tree, so what a run may dispatch is for the instance's policy to limit.
- **A question no one waits for is closed.** When the asker's run is cancelled, its `timeout` is over or its connection closes, the question becomes `unanswered`. The latest 200 closed questions are kept.
- **A remembered answer is for the same `subject` of the same `group`, letter for letter.** Its question is not shown to anyone, and goes to `closed` with `remembered: true`. A question without a group or a subject cannot be remembered, and an `answer` that asks for it is refused. An answer that is none of the choices now offered is not given.
- **A restart closes what was open.** Forge has failed those who asked with `service_unavailable` by then. Closed questions and remembered answers stay.
- **A question sent with `--async` has no one waiting.** It stays open until it is answered or the inbox restarts.
