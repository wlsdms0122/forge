# Ember

Ember is an agent that lives between its wakings. It is asleep until a clock, a person, an answer or a letter wakes it, does what there is to do, and goes back to sleep. It keeps one conversation, so it knows what it did before. Where only a person can decide it leaves a question in the [inbox](Inbox.md) and goes on with the rest.

It is made of workflows, the inbox and the mailbox, and the daemon knows nothing of it. How an agent lives is in the [package](Package.md) `ember`, which lies beside the program. What makes one agent itself is a file of yours, and the package has the first one to copy. Use it as it is, make agents of your own out of it, or take it for an example and write another kind.

## Light it

`forge` and `forge-inbox` have to be on your `PATH`. They lie in one folder. Start the daemon, and leave it running in its terminal. It prints nothing there while all is well, and `forge status` in another terminal says how it stands:

```sh
forge serve
```

In the other terminal, copy the first agent and its policy into the home of the instance, `~/.config/forge/default`:

```sh
cp -Rn "$(dirname "$(realpath "$(command -v forge)")")/../lib/forge/package/ember/template/." ~/.config/forge/default/
```

These are two files, `document/agent/ember.yaml` and `policy/ember.yaml`, and `-n` leaves alone what you have there already. If you have moved your workflows or your policy with a `[directory]` in `config.toml`, copy each file to where you keep them instead.

Open `~/.config/forge/default/document/agent/ember.yaml`, and say two things in it:

- `cwd`: the folder the agent looks after, as an absolute path. Without one it works among your workflows.
- `role`: who it is and what it does. The one that is there looks after a folder.

Say in `~/.config/forge/default/config.toml`, which you make if there is none, what the agent may do. The two lines are at the top of the agent's file as well. What is not named here it cannot do, and it cannot ask to be let. As it is written it reads whatever you can read, leaves questions, writes letters and changes no file:

```toml
[permission.ember]
claude = ["--tools", "Bash,Read,Glob,Grep", "--allowedTools", "Read", "Glob", "Grep", "Bash(ls *)", "Bash(forge workflow dispatch inbox:leave.yaml *)", "Bash(forge workflow dispatch mailbox:tell.yaml *)", "--permission-mode", "dontAsk", "--setting-sources=", "--strict-mcp-config"]
```

To have it change files, add `Edit,Write` to what is after `--tools`, and `"Edit", "Write"` after `--allowedTools`.

Have the daemon read the file, and speak to the agent:

```sh
forge reload
forge workflow dispatch agent/ember.yaml --inputs '{"prompt": "What is in this folder?"}'
```

`forge reload` names `permission.ember.claude` among what it applied, and the answer of the agent is printed as `output`. Where the agent asks you something, the question waits in the inbox. Nothing brings it to you, so look there:

```sh
forge-inbox list
forge-inbox answer <id> --text "Yes, both."
```

A choice that the list shows is given by its id, in the place of `--text` or before it. Your answer wakes the agent, which goes on with it while your terminal is free. What came of it you hear by asking the agent, which remembers. Where its turn failed, `log/forge.log.jsonl` in the home says why.

To have it wake by itself, give it a clock:

```sh
forge schedule create --id morning --workflow agent/ember.yaml --every 1h --concurrency skip --inputs '{"prompt": "Look around, and do what there is to do."}'
```

Every waking with a `prompt` is a turn of the model, whether there is anything to do or not. One without a prompt only has it hear what is kept for it, and where nothing is, no model is called.

## Make one of your own

Copy `agent/ember.yaml` to `agent/<name>.yaml`. The name of the file is the agent's, and its session is `<name>` (or `<name>/<title>` when several conversations share one file). In the file:

- `session`: the default is the conversation it goes on with where none is given. Change it to `<name>`.
- `role`: who it is and what it does. What a command is for, say it here. How it asks, what a letter is and how it sleeps it is told by `ember:turn.yaml`. It is told once: a conversation that is open goes by the role it was told, and hears an edited one after a `compact` or a `/clear`.
- `permission`, `model`, `effort`, `cwd`: what it may do, what it thinks with, how deeply and where it works. Two agents that may do the same can name one permission.

In `policy/ember.yaml`, say what it may start, with a line as `agent/ember.yaml` has it:

```yaml
"cli:agent/<name>.yaml": ["ember:turn.yaml", "inbox:leave.yaml", "mailbox:tell.yaml"]
```

An answer and a letter wake every agent in `agent/`, which the file says already. The new one has a principal, a memory, questions and letters of its own.

`ember:turn.yaml` is used from where it lies, and is as new as your Forge. Keep what is yours in the file of the agent.

## What to expect of it

- **A question holds nothing back.** It is for what the agent can go on without. What it must never do is kept from it by the permission, and not by its asking first.
- **An answer is told once.** It is taken as the agent wakes. Where that turn fails, the answer is among the closed questions of the inbox, and the agent does not hear of it.
- **An answer that comes in the middle of a turn is heard after it**, in a turn of its own. A letter is heard between the tool calls.
- **A command that is refused** is told to it as its backend tells it. Ember says beforehand that one refusal is not about the others, and that each command is to be a plain one.
- **It does not live without the inbox.** Where you turn that package off, each waking fails and says so. Without the mailbox it works as before and hears no letters, and a waking with nothing else to hear fails.
