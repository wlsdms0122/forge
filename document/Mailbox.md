# mailbox

`mailbox` holds the letters agents leave each other. It is a service that comes with Forge, and keeps them under the name they are for, until someone takes them. A name is a text and nothing more: whether anyone reads under it, and whether it is a session, is for those who write and read to agree on. The mailbox wakes no one.

## Run it

`open-package build` leaves `mailbox` beside `forge`, and it is to stay there: a daemon puts the folder of its own binary first on the `PATH` of what it starts, and so finds `mailbox` by its name. Where `forge` is started through a link, that is the folder of the link, and `mailbox` needs a link there too. It runs as a managed service, declared in the instance's `config.toml`:

```toml
[service.mailbox]
command = ["mailbox", "serve", "--file", "mailbox.json"]
working_directory = "state"
```

`forge reload` starts it, and `forge service status` tells how it does. `--file` is where it keeps everything. The directory of the file has to exist, as `state` of an instance does, and each instance needs a file of its own.

- **It touches neither the socket nor a token.** `serve` runs `forge service register` as a child and speaks to it over standard input and output.
- **The other commands go through `forge service send`.** They take the instance and the token from `FORGE_INSTANCE` and `FORGE_ACCESS_TOKEN`, as `forge` does, run the `forge` that `FORGE_BIN` names, or the one on `PATH`, and exit with its status where the call fails.
- **A payload is an object of one key.** A key the service does not know is refused, and so is a request it cannot carry out: the `send` fails with `service_failed`, and the message says why. `forge service describe mailbox` prints what it takes.
- **A change is on disk before anyone hears of it.** The file is replaced whole, so a crash leaves the old one or the new one. Where the file cannot be written, the service stops. Where it does not read, the service does not start and leaves it alone: mend it, or move it away to begin anew. One process keeps a file: a second `serve` on it says so and exits. It holds the lock on `<file>.lock`, an empty file that stays. The daemon gives up after a few tries, and `forge service run mailbox` has it try again.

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

## Agents that write to each other

The repository's `resource/workflow/` has agents hear their letters. `mailbox/listen.yaml` has a session hear them, between the tool calls of a turn and as turns of their own. `mailbox/tell.yaml` leaves a letter and starts the workflow that opens the reader's session, with an empty `prompt`. `agent/researcher.yaml` and `agent/builder.yaml` are two agents to begin from, and the commands of the second are allowed one by one through the [inbox](Inbox.md), which has to run for it.

1. Copy `resource/workflow/mailbox` and `resource/workflow/agent` into the instance's `document/`.
2. Declare the permission the two agents name in `config.toml`. It lets `claude` run the one command that writes a letter, and nothing else:

```toml
[permission.correspond]
claude-cli = ["--tools", "Bash", "--allowedTools", "Bash(forge workflow dispatch mailbox/tell.yaml *)", "--permission-mode", "dontAsk", "--setting-sources=", "--strict-mcp-config", "--disable-slash-commands"]
```

3. `forge reload`, and say who may start what in a file under `policy/`. A daemon refuses every start no rule allows, so whoever starts the first agent needs a line as well, here the holder of the token the daemon began with:

```yaml
"cli:agent/researcher.yaml": [mailbox/listen.yaml, mailbox/tell.yaml]
"cli:agent/builder.yaml": [mailbox/listen.yaml, mailbox/tell.yaml]
"cli:mailbox/tell.yaml": [agent/researcher.yaml, agent/builder.yaml]
"system:admin": [agent/researcher.yaml, agent/builder.yaml, mailbox/tell.yaml]
```

```sh
forge workflow dispatch agent/researcher.yaml --inputs '{"session": "researcher/schema", "prompt": "Ask builder/app which schema it builds on."}'
```

- **The name of a letter is the name of a session**, `<agent>/<title>`, and `agent/<agent>.yaml` opens it unless `tell` is given another `workflow`. Names are in lowercase, as Forge holds them, and `tell` refuses one that Forge would not take. Where the reader cannot be started, `tell` fails and says that the letter is kept and that there may be no one to read it.
- **What a letter is, is said each time letters are handed over.** An agent that has not had its first words yet, or whose conversation was compacted, is told as well.
- **A run opened by a letter fails where the mailbox does not answer.** The letter waits, and a later run of the session reads it. In the middle of a turn the turn goes on without its letters.
- **A letter handed to a turn that then fails, or is cancelled, is not handed over again.** It is among the delivered.
- **A letter waits for the next run or tool call where the run that was to read it never came**, as after a restart of the daemon. An empty `prompt` for the session has it read.
- **No one stops two agents who go on writing to each other.** A person's words take their turn between the letters. `forge workflow active` shows the runs, and `mailbox list` the letters.
- **Each letter starts a run.** Those that wait for a busy session count against `maximum_active_runs` of the instance, 256 where `[pool]` says nothing, and past it every new run is refused, also those that have nothing to do with letters.

## Look in from a terminal

```console
$ mailbox list
delivered
  l-80  12-25 14:02  run r-19e0b7 "atlas/build" to atlas/review  taken 12-25 14:02
      | Tests are green. (and 2 more)

waiting
  l-81  12-25 14:10  run r-5d1c2a "atlas/build" to atlas/review
      | The schema moved to v2.
$ mailbox take atlas/review
l-81  12-25 14:10  run r-5d1c2a "atlas/build"
      | The schema moved to v2.
```

`list` takes nothing. `take` is for a name no one reads any more: whoever reads under it does not get those letters. It ends with how many more wait, where one take did not give them all. Both print the service's answer as it is with `--json`, and otherwise show a control character as its number.

## What the mailbox takes

| Payload | Answer |
|---|---|
| `{"send": {to, text, name?}}` | `{id}`, once the letter is kept. It does not wait for a reader |
| `{"take": {name}}` | `{letters, remaining}`: those that wait under the name, the first sent first, and how many still wait |
| `{"list": {}}` | `{waiting: {<name>: [letter]}, delivered: [letter]}`, the latest 200 delivered, the latest last |

| | Fields |
|---|---|
| a letter from `take` | `id`, `from: {run?, root?, says?}`, `sent_at`, `text` |
| a letter in `waiting` | those, and `from.origin`, what started the sender's run |
| a letter in `delivered` | those, `to`, `taken_at` and `taken_from: {run?, root?, origin}` |

A sender outside every run has neither `run` nor `root`.

## What to expect of the mailbox

- **A letter goes to one take.** Of two that take the same name at once, one gets it.
- **A take whose caller leaves before the answer gives its letters back.** They wait again in their places, ahead of those sent since. The mailbox can do this for the latest 200 takes that found something.
- **A letter an answer carried is delivered, read or not.** Where the caller goes away while the answer is on its way, or the mailbox is killed between writing the file and answering, the letter does not wait any more. `list` shows it for as long as it is among the latest 200 delivered. So does a `take` sent with `--async`, whose answer goes to no one.
- **A `text` is 8,000 UTF-16 units at most**, and `to` and `name` are 1,000. A longer one is refused. Keep what is long in a file and send its path.
- **A take gives one letter at least, and no more than 9,300 UTF-16 units of their JSON together.** An agent on `claude` reads 10,000 at once, the least of the backends, and the rest is for what the workflow says of them. One letter of many quotes or line breaks can be larger on its own, since JSON doubles them. `remaining` says whether to take again.
- **Anyone who may call the mailbox may take under any name.** A name is no secret and no lock.
- **A restart keeps everything.** Letters go on waiting, and ids go on counting.
