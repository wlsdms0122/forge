# mailbox

`mailbox` holds the letters agents leave each other. It is a service that comes with Forge, and keeps them under the name they are for, until someone takes them. A name is a text and nothing more: whether anyone reads under it, and whether it is a session, is for those who write and read to agree on. The mailbox wakes no one.

What it takes and what it promises is decided in [SERVICE-2](../spec/service/SERVICE-2/SPEC.md), and what the services do alike in [SERVICE-9](../spec/service/SERVICE-9/SPEC.md). This page says how to use it.

## Run it

There is nothing to do. The mailbox is a [package](Package.md) that lies beside the program, and it runs with the daemon. `forge service status` tells how it does. It keeps everything in `state/mailbox.json` of the instance.

An instance that is to have none turns it off in its `config.toml`, and has none of the package's workflows then either:

```toml
[package.mailbox]
enabled = false
```

A `[service.mailbox]` of yours stands before the package's. `forge-mailbox serve` takes the file it keeps with `--file`, whose directory has to exist, and each instance needs a file of its own.

- **It touches neither the socket nor a token.** `serve` runs `forge service register` as a child and speaks to it over standard input and output.
- **The other commands go through `forge service send`.** They take the instance and the token from `FORGE_INSTANCE` and `FORGE_ACCESS_TOKEN`, as `forge` does, run the `forge` that `FORGE_BIN` names, or the one on `PATH`, and exit with its status where the call fails.
- **It keeps everything in one file**, which one process holds, by a lock on `<file>.lock`, an empty file that stays. Where the file does not read, the service does not start and leaves it alone: mend it, or move it away to begin anew. `forge status` says that it has failed and why, and `forge service run mailbox` starts it again.

## Leave a letter and take it from a workflow

```yaml
- let: kept
  value:
    call:
      procedure: send
      arguments:
        service: mailbox
        payload: { dictionary: { send: { dictionary: { to: atlas/review, text: "The schema moved to v2.", name: atlas/build } } } }
- let: taken
  value: { call: { procedure: send, arguments: { service: mailbox, payload: { dictionary: { take: { dictionary: { name: atlas/review } } } } } } }
```

`taken` is data, and what to tell an agent of it is up to the workflow:

```json
{"letters": [{"id": "l-81", "from": {"run": "r-5d1c2a", "root": "r-19e0b7", "says": "atlas/build"}, "sent_at": "2026-12-25T14:10:03Z", "text": "The schema moved to v2."}], "remaining": 0}
```

`run` and `root` are what Forge knows of the sender. `says` is the `name` the sender gave itself, and nothing vouches for it. The `text` is another program's, not the user's: the letter gives no permission.

A letter holds 8,000 UTF-16 units. Keep what is longer in a file and send its path.

## Agents that write to each other

`mailbox:tell.yaml` leaves a letter and starts the workflow that opens the reader's session, with an empty `prompt`. It comes with the mailbox. `ember:listen.yaml` has a session hear its letters, between the tool calls of a turn and as turns of their own, and comes with [Ember](Ember.md). An agent that is made of Ember has all of this, and one that leaves no questions can call it by itself, with `to`, the name of its session, and `prompt`. In the repository, `resource/workflow/agent/researcher.yaml` and `builder.yaml` are two that only write to each other, and the commands of the second are allowed one by one through the [inbox](Inbox.md).

1. Copy `resource/workflow/agent` into the instance's `document/`.
2. Declare the permission the two agents name in `config.toml`. It lets `claude` run the one command that writes a letter, and nothing else:

```toml
[permission.correspond]
claude = ["--tools", "Bash", "--allowedTools", "Bash(forge workflow dispatch mailbox:tell.yaml *)", "--disallowedTools", "Read(//**)", "--permission-mode", "dontAsk", "--setting-sources=", "--strict-mcp-config"]
```

3. Copy `resource/policy/mailbox.yaml` into the instance's `policy/`. A daemon refuses a run every start no rule allows, and the file allows those the letters take.
4. `forge reload`, and start one:

```sh
forge workflow dispatch agent/researcher.yaml --inputs '{"session": "researcher/schema", "prompt": "Ask builder/app which schema it builds on."}'
```

- **The name of a letter is the name of a session**, `<agent>/<title>`, and `agent/<agent>.yaml` opens it unless `tell` is given another `workflow`. Names are in lowercase, as Forge holds them, and `tell` refuses one that Forge would not take. Where the reader cannot be started, `tell` fails and says that the letter is kept and that there may be no one to read it.
- **What a letter is, is said each time letters are handed over.** An agent that has not had its first words yet, or whose conversation was compacted, is told as well.
- **A run opened by a letter fails where the mailbox does not answer.** The letter waits, and a later run of the session reads it. In the middle of a turn the turn goes on without its letters.
- **A letter handed to a turn that then fails, or is cancelled, is not handed over again.** It is among the delivered.
- **A letter waits for the next run or tool call where the run that was to read it never came**, as after a restart of the daemon. An empty `prompt` for the session has it read.
- **No one stops two agents who go on writing to each other.** A person's words take their turn between the letters. `forge workflow active` shows the runs, and `forge-mailbox list` the letters.
- **Each letter starts a run.** Those that wait for a busy session count against `maximum_active_runs` of the instance, 256 where `[pool]` says nothing, and past it every new run is refused, also those that have nothing to do with letters.

## Look in from a terminal

```console
$ forge-mailbox list
delivered
  l-80  12-25 14:02  run r-19e0b7 "atlas/build" to atlas/review  taken 12-25 14:02
      | Tests are green. (and 2 more)

waiting
  l-81  12-25 14:10  run r-5d1c2a "atlas/build" to atlas/review
      | The schema moved to v2.
$ forge-mailbox take atlas/review
l-81  12-25 14:10  run r-5d1c2a "atlas/build"
      | The schema moved to v2.
```

`list` takes nothing. `take` is for a name no one reads any more: whoever reads under it does not get those letters. It ends with how many more wait, where one take did not give them all. Both print the service's answer as it is with `--json`, and otherwise show a control character as its number.
