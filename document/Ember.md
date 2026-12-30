# Ember

Ember is an agent that lives between its wakings. It is asleep until a clock, a person, an answer or a letter wakes it, does what there is to do, and goes back to sleep. It keeps one conversation, so it knows what it did before. Where only a person can decide it leaves a question in the [inbox](Inbox.md) and goes on with the rest.

It is made of workflows, the inbox and the mailbox, and the daemon knows nothing of it. Use it as it is, make agents of your own out of it, or take it for an example and write another kind.

## Light it

The [inbox](Inbox.md#run-it) and the [mailbox](Mailbox.md#run-it) have to run. The first does by itself.

1. Copy `resource/workflow` into the instance's `document/`, and `resource/policy/ember.yaml` into its `policy/`. In `agent/ember.yaml`, give its `invoke` a `cwd`, the folder it looks after. Without one it works in the working directory, among the workflows.
2. Say in `config.toml` what it may do. What is not named here it cannot do, and it cannot ask to be let:

```toml
[permission.ember]
claude = ["--tools", "Bash,Read,Glob,Grep,Edit,Write", "--allowedTools", "Read", "Glob", "Grep", "Bash(ls *)", "Bash(forge workflow dispatch inbox:leave.yaml *)", "Bash(forge workflow dispatch mailbox/tell.yaml *)", "--permission-mode", "dontAsk", "--setting-sources=", "--strict-mcp-config"]
```

3. `forge reload`, and set the bell, which wakes whoever's question was answered. One is enough for every agent of the instance. The run goes on for as long as the daemon does, and the schedule brings it back after a restart:

```sh
forge schedule create --id bell --workflow inbox:wake.yaml --every 1m --concurrency skip
```

4. Speak to it, or give it a clock:

```sh
forge workflow dispatch agent/ember.yaml --inputs '{"prompt": "What is in this folder?"}'
forge schedule create --id morning --workflow agent/ember.yaml --every 1h --concurrency skip --inputs '{"prompt": "Look around, and do what there is to do."}'
```

Every waking with a `prompt` is a turn of the model, whether there is anything to do or not. One without a prompt only has it hear what is kept for it, and where nothing is, no model is called.

## Make one of your own

Copy `agent/ember.yaml` to `agent/<name>.yaml`. The name of the file is the agent's, and its conversations are `<name>/<title>`. In the file:

- `session`: the default is the conversation it goes on with where none is given, `<name>/home`.
- `role`: who it is and what it does. What a command is for, say it here. How it asks, what a letter is and how it sleeps it is told by `ember/turn.yaml`. It is told once: a conversation that is open goes by the role it was told, and hears an edited one after a `compact` or a `/clear`.
- `permission`, `model`, `cwd`: what it may do, what it thinks with and where it works, each its own.

In `policy/`, give it the lines `agent/ember.yaml` has. It has a principal, a memory, questions and letters of its own.

`ember/turn.yaml` is not meant to be changed. Keep what is yours in the file of the agent, and copy the other anew when you want what a release changed in it.

## What to expect of it

- **A question holds nothing back.** It is for what the agent can go on without. What it must never do is kept from it by the permission, and not by its asking first.
- **An answer is told once.** It is taken as the agent wakes. Where that turn fails, the answer is among the closed questions of the inbox, and the agent does not hear of it.
- **An answer that comes in the middle of a turn waits for the next one**, which the bell starts. A letter is heard between the tool calls.
- **A command that is refused** is told to it as its backend tells it. Ember says beforehand that one refusal is not about the others, and that each command is to be a plain one.
