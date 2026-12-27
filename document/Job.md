# The job service

`job` keeps the records of work that outlives the sessions that do it. It is a service that comes with Forge. A job says what is to be done, how far it has come and who did what, so that whoever picks it up next goes on from that alone. What is on one, and how it changes, is [SERVICE-7](../spec/service/SERVICE-7/SPEC.md).

## Running it

`open-package build` leaves `forge-job` beside `forge`, and it is to stay there: a daemon puts the folder of its own binary first on the `PATH` of what it starts, and so finds `forge-job` by its name. An instance runs it once its `config.toml` declares it:

```toml
[service.job]
command = ["forge-job", "serve", "--directory", "job"]
working_directory = "state"
```

`forge reload` starts it. The jobs are in `state/job`, a file for each. They are read as the service starts, so change one by hand only while it is stopped. One that does not read stays as it is, and `forge-job list` names it. The jobs a daemon before 0.16 kept are not read.

An agent whose tools are held to patterns has to be let run it: `Bash(forge *)` does not let it run `forge-job`, which takes a `Bash(forge-job *)` of its own. A workflow needs neither, and sends to the service with `send`.

## Working from a job

```console
$ forge-job create --id release --title "Release the tool" --status todo --plan '["write the notes", "tag it"]'
$ forge-job update release --status doing
$ forge-job update release --item 1 --item-status done --note "The notes are in NOTES.md."
$ forge-job show release
$ forge-job list --status doing
$ forge-job delete release
```

Hand the id to an agent. It reads the job with `show`, and says with `update` how far it came. The first `update` of a run takes the job up, also one that says nothing else: from then on `show` and `list` tell others that the run goes on it, and `show` tells how the run ended, also where it died before it could say so.

- A status, of a job and of an item of its plan, is one of `todo`, `doing`, `blocked`, `done` and `dropped`. The service sets none by itself: a job that is `doing` and has no run that goes was left by one. One that is `blocked` waits for an answer from outside those who do it, or for another job.
- `--refs` holds whatever there is to read for the work, and the address it came from as well. `forge-job list --ref <address>` finds the jobs of one.
- Work that somebody else could pick up by itself is a job of its own, made with `--parent-job`. `forge-job show <parent>` tells how far each has come.
- A run writes on a job only while it goes. A process it left behind is refused, since the token of a run ends with it.
- `forge-job` speaks to the daemon and with the token of its environment, and exits as `forge` does. A script reads that and `--json`.
- The service tells nobody that a job is done. Whoever closes the last part leaves a letter, or starts the run that goes on.
