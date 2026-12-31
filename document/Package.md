# Packages

A service is a program that stays up. A workflow is a file that runs when it is called. A package is neither: it is a box that carries both under one name, to another machine or another person.

So there is nothing to choose between a service and a package. What only you use goes into your own configuration and your own working directory. When someone else is to have it, put it in a box.

## Use one

The packages that come with Forge lie beside the program, and a daemon finds them as it starts:

```
bin/forge
lib/forge/package/greeting/package.toml
```

There is nothing to configure for them. The services of a package are there as if you had written them, and its workflows are called by the name of the package, a `:` and their path:

```sh
forge workflow dispatch greeting:greet/ask.yaml
```

On the command line a path with a name in front is always the package's, and a path without one is always yours. Neither hides the other.

`forge status` shows the packages there are, and for each service whose it is. A package that does not read is left out. The daemon starts without it, and `forge status` says why.

### Turn one off

```toml
[package.greeting]
enabled = false
```

Its services and its workflows are gone once the daemon starts again. Whoever calls one of the workflows is told that the package is turned off, and a service of it is as one nobody declared.

### Put a service of yours in its place

A `[service.<name>]` in your `config.toml` stands before one of the same name in a package. Write the whole table: nothing of the package's is taken over into yours. A relative path in it is under the folder of your `config.toml`, so a program of the package is written with its absolute path. This is also how you give a service of a package a variable of your own, a token say, without changing the package. `forge status` shows where the package lies.

### What it may start

You may start all of it, and the workflows of a package may start each other. Everything else that goes in or out is granted by you:

```yaml
"cli:agent/mine.yaml": ["greeting:greet/ask.yaml"]    # yours may start the package's
"system:schedule:morning": ["greeting:greet/ask.yaml"]
"cli:greeting:greet/ask.yaml": ["report/*"]           # the package's may start yours
```

A schedule that a workflow of a package makes fires as `system:schedule:<id>`, so it needs such a line as well, whatever the package may start by itself. One that the package writes in its `package.toml` needs none, since it starts the package's own. `forge schedule list` shows it as `greeting:<name>`, and `forge schedule disable greeting:<name>` pauses it, which its next version leaves so.

A line you wrote before you had packages may reach them. `"cli:*"` is every run, those of a package among them, and `greet*` matches `greeting:greet/ask.yaml` where `greet/*` does not.

To let someone start one workflow of a package is to trust all of the package, since that one may start the rest. A package runs its programs as you, with all the daemon has in its environment, and may start them with the daemon.

## Put what you have in a box

Here is a service in `config.toml` and a workflow that asks it something:

```
<home>/config.toml               [service.greeter]
<home>/bin/greeter               the program
<home>/document/greet/ask.yaml   sends to greeter
<home>/document/greet/word.md    what ask.yaml reads
```

And here is the same as a package named `greeting`:

```
greeting/package.toml            format, name, [service.greeter]
greeting/bin/greeter
greeting/workflow/greet/ask.yaml
greeting/workflow/greet/word.md
```

The table of the service moves as it is written, where the program is named by a relative path. That is under the folder of the file that holds the table, so `bin/greeter` leads to the program in both:

```toml
format = 1
name = "greeting"

[service.greeter]
command = ["bin/greeter"]
spawn_on_send = true
```

Look at these in the table before you hand it on:

| what | why |
|---|---|
| an absolute path | it leads to your folder, and not to the one of whoever uses the box |
| `command = ["python3", "bin/greeter.py"]` | only the program is looked for under the folder, and an argument is handed over as it is written. Make the file a program with a first line `#!/usr/bin/env python3`, and write `["bin/greeter.py"]` |
| `working_directory` and `log_file` | they are under the folder of the box, which its next version replaces. Leave them out: a log then goes to `state/services/greeter.log` of the instance |
| `environment` | it goes along with the box. Leave out a token of yours, and say which variable the program needs. Whoever uses the box sets it for the daemon, or writes the table in their own `config.toml` |

The workflows move as they are written too. A path a step gives is under the folder its workflow is in, so `resource: greet/word.md`, `dispatch: greet/ask.yaml` and `cwd: greet` mean the package's files once they are in the package. Four things need a look:

| what | why |
|---|---|
| a workflow outside the box that yours calls | it needs the name of its package in front. One in the working directory of whoever uses the box is out of reach for a step, and is called by a command: `forge workflow dispatch agent/x.yaml` |
| a command, as `shell: [forge, workflow, dispatch, greet/ask.yaml]` | on a command line a path without a name is the user's. Write `greeting:greet/ask.yaml` |
| what you tell an agent to run | it types commands, so the same |
| `shell: [python3, greet/count.py]` without a `cwd` | a command runs in the working directory of whoever uses the box. With `cwd: .` it runs in the box. Where it is to work out there and only its program is in here, `locate` answers the path of the program |

The first and the last may be written so before the move, and then mean the same before and after it.

An agent opened without a `cwd` works in the working directory of whoever uses the box as well.

What is to happen at a time goes into `package.toml` as well, written [as in `config.toml`](Instance.md#start-something-at-a-time). It starts a workflow of the box and no other:

```toml
[schedule.morning]
workflow = "greet/ask.yaml"
at = "09:00"
timezone = "Asia/Seoul"
```

The workflows lie in `workflow/`, and so does a program that one of them runs. One that only the table of a service names may lie anywhere in the box.

What sends to the service still says `greeter`, since an instance has one service of a name. Take the old table out of your `config.toml` when you try the box: a table of yours stands before the package's, and the old program would answer.

A workflow goes by another name from now on: `greet/ask.yaml` is `greeting:greet/ask.yaml`. Whatever calls it from outside the box has to say so, which is your other workflows, your schedules and the lines of your policy. `greet/*` in a policy reaches nothing in the box. Take the old files away as well: a schedule that still names `greet/ask.yaml` goes on running the old one without a word, and is refused once the file is gone.

A workflow the program itself starts is called by its address, and needs a line in the policy of whoever uses it: `"service:greeter": ["greeting:greet/ask.yaml"]`. The workflows of a package may start each other without one, and its services may not.

A program that keeps something writes it under `$FORGE_STATE`, which the daemon gives to all it starts, and not beside itself: the folder of a package is replaced by its next version. That folder is one for the whole instance, so give the file a name nobody else will take.

### Try it

A daemon has one folder of packages. Name one of yours, put the box in it, and start the daemon again:

```toml
[directory]
package = "package"
```

It stands in place of the one that ships. A package may be a link, so link those of the other folder that you want beside yours. `forge status` tells for each package where it lies.

A workflow you change in the box is read as it is the next time it runs. For all else start the daemon again: `package.toml` is read as it starts, and a link is followed then. `forge reload` says under `restart` which packages are another one by now, and nothing of a `package.toml` that was changed.

[FORGE-27](../spec/engine/FORGE-27/SPEC.md) has the rules.
