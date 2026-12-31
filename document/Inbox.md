# inbox

`inbox` holds the questions programs ask a person, and hands the answers back. It is a service that comes with Forge: a workflow asks with `send`, and waits, or leaves the question and has the answer taken later. A person answers from a screen or a terminal, whenever they come to it.

It does not know what a question is about. Whether to ask is up to the asker, and how a question looks is up to the screen. In between there is a text, some choices and an answer.

What it takes and what it promises is decided in [SERVICE-4](../spec/service/SERVICE-4/SPEC.md), and what the services do alike in [SERVICE-9](../spec/service/SERVICE-9/SPEC.md). This page says how to use it.

## Run it

There is nothing to do. The inbox is a [package](Package.md) that lies beside the program, and it runs with the daemon. `forge service status` tells how it does. It keeps everything in `state/inbox.json` of the instance.

An instance that is to have none turns it off in its `config.toml`, and has none of the package's workflows then either:

```toml
[package.inbox]
enabled = false
```

A `[service.inbox]` of yours stands before the package's. `forge-inbox serve` takes the file it keeps with `--file`, whose directory has to exist, and each instance needs a file of its own.

- **It touches neither the socket nor a token.** `serve` runs `forge service register` as a child and speaks to it over standard input and output.
- **The other commands go through `forge service send`.** They take the instance and the token from `FORGE_INSTANCE` and `FORGE_ACCESS_TOKEN`, as `forge` does, run the `forge` that `FORGE_BIN` names, or the one on `PATH`, and exit with its status where the call fails.
- **It keeps everything in one file**, which one process holds, by a lock on `<file>.lock`, an empty file that stays. Where the file does not read, the service does not start and leaves it alone: mend it, or move it away to begin anew. `forge status` says that it has failed and why, and `forge service run inbox` starts it again.

## Answer from a terminal

```console
$ forge-inbox list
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
$ forge-inbox answer 3f9a12bc allow
$ forge-inbox answer 3f9a12bc deny --text "not on a Friday"
$ forge-inbox answer 3f9a12bc allow --remember
```

`forge-inbox list --json` prints the service's answer as it is. A control character in a question is shown as its number, so that a text cannot repaint the line it is on.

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
- An `allow` stands in for a permission that does not grant the call. What a rule of `claude` forbids or has a person asked about, in `--disallowedTools` or in your own settings, stays refused.
- A hook of `codex` has no answer that allows a call, and an `allow` fails its turn. On `codex` return `null` in its place, which leaves the call to the session's permission.
- `send` takes a `timeout`. Without one a question waits as long as its run does.

## Leave a question

An agent that can go on without the answer leaves the question. It gets the `id` at once and no one waits. The question is there through any restart until a person answers it, and then the answer waits under its `group` until someone takes it:

```console
$ forge service send inbox --json --payload '{"leave": {"group": "librarian/desk", "title": "Where does my-years-at-sea.txt belong?", "choices": [{"id": "fiction", "title": "Fiction"}, {"id": "fact", "title": "Fact"}]}}'
{"id":"f0a112c0"}
$ forge-inbox answer f0a112c0 fiction
$ forge service send inbox --json --payload '{"take": {"group": "librarian/desk"}}'
```

- Leave the question where the work can go on, and ask it where it cannot, as before a command.
- Take under a group of your own. Whoever else takes under it gets your answers.
- The inbox wakes no one. `inbox:leave.yaml` leaves a question for an agent's session, and [whoever answers](#who-wakes-the-one-who-asked) has it woken. [Ember.md](Ember.md) says how to set up an agent.
- `forge-inbox withdraw <id>` closes a question that needs no answer any more.

## Who wakes the one who asked

The one who answers. `forge-inbox answer` keeps the answer and then runs `inbox:wake.yaml`, which starts `agent/<agent>.yaml` for every group `<agent>/<title>` an answer waits under. Where that does not come about, the answer is kept all the same:

```console
$ forge-inbox answer 3f9a12bc allow
The answer is kept, but ember/home is not woken yet: PolicyDenied: dispatch: principal 'cli:inbox:wake.yaml' is not allowed to call workflow 'agent/ember.yaml' (policy/*.yaml)
To try again: forge workflow dispatch inbox:wake.yaml
```

- `inbox:wake.yaml` needs a line in your policy to start your agents: `"cli:inbox:wake.yaml": ["agent/*"]`.
- The command waits for `inbox:wake.yaml` for 10 seconds at most. Where every step slot of the instance is taken, by agents in their turns say, the run waits for one, goes on without the command and wakes them then.
- The command exits 0 once the answer is kept, so a program that wants to know who was woken reads `--json`: `{"left":[{"group":"ember/home","reason":"…"}],"woken":[]}`. It tells of every group an answer waits under, and not only of the one whose question was answered.
- Waking twice does no harm. The first turn reads the answer, and the second finds nothing and calls no model.
- An answer that nobody woke for waits for the next run of `inbox:wake.yaml`, by whoever answers next. To have it looked for now and then as well, write a schedule in `config.toml`:

```toml
[schedule.wake]
workflow = "inbox:wake.yaml"
at = "09:00"
timezone = "Asia/Seoul"
```

## Follow it from a screen

A screen calls `list` once, and then `wait` with the `revision` of the last answer, over and over. An `answer` it sends is taken as long as it is sent from outside every run. After one to a question that was `left` it dispatches `inbox:wake.yaml`, which answers with whom it woke and whom it `left` and why.
