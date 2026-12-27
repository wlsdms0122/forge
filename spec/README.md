# The Forge specification

This is where what is decided about Forge is kept. Whatever is built or done for Forge follows it, and nothing that work does adds to it. Where a decision lands a cost on the work, or where it cannot be measured, the spec that makes the decision says so in a **Note.**, so whoever does the work next is told rather than left to find it.

**This describes Forge 0.14.0 and what is decided for the next release.** The specification was begun after 0.14.0, so a spec of what already held then names that release as its own.

## What Forge is

Forge is an engine that runs workflows written as data and lends them what a language alone does not reach: commands, agent sessions, files, other workflows and services. It is in two parts, each with a series of its own. **The engine** is the daemon, its verbs and what it keeps ([`engine/`](engine/FORGE-1/SPEC.md)). **The services** are the programs that come with it and stand beside it, the inbox and the mailbox, and the workflows made for them ([`service/`](service/SERVICE-1/SPEC.md)).

- **The engine does not know what is built on it.** An agent that wakes by itself, asks, and goes on is a composition of workflows, sessions, schedules and services, and so is everything else a workflow is for. Nothing in the engine names one ([FORGE-1](engine/FORGE-1/SPEC.md#what-is-above)).
- **The services are users of the engine.** They reach it as anyone's program does, and the engine does not know them. So a spec of SERVICE links to FORGE, and a spec of FORGE names nothing of SERVICE.
- **The meaning is Forge's and the means are the backend's.** What a verb means does not depend on which agent carries it out, and what a backend cannot do is refused rather than passed over ([FORGE-1](engine/FORGE-1/SPEC.md#backends)).
- **The language is not its own.** A workflow is a [Warp](https://github.com/wlsdms0122/warp-runtime-swift) program in Warp's [YAML notation](https://github.com/wlsdms0122/warp-frontend-yaml). Forge lends it verbs and adds nothing to the language.

The documents of the repository, in [`document/`](../document/), say how to use Forge and decide nothing. What they say of a rule is the spec's to say, and where the two differ the spec holds.

## How the specification works

The specification is a record of decisions, kept as specs. A spec is not rewritten once it is decided. When what it decides has to change, a new spec replaces it, and the old one stays where it was: what held before is still there to read, it is plain that it no longer holds, and the spec that replaced it says what holds instead. So the specification is also the project's history, and it can be read in the order things were decided.

A spec belongs to a series. A series is a folder that holds a `TEMPLATE.md`, and the template gives the series' prefix, the fields a spec's head may write and the sections every spec holds. `spec/` is a series itself when it holds a template, and each folder in it that holds one is a series too. Beside its series, `spec/` holds this page and the review in [`review/`](review/README.md), and nothing else.

A spec is a folder `<PREFIX>-N/` in its series: its `SPEC.md`, and beside it, in folders, the resources only that spec needs, such as the cases that measure it. What the project uses everywhere, its tools and its code, is not a spec's to hold. `<PREFIX>-N` is the spec's key and names it across the specification. N is the next number free in the series when the spec is drafted, it is never used again, and it says nothing else about the spec.

A `SPEC.md` opens with `# <PREFIX>-N:` and its title, then the fields its template declares, in the template's order. Status is always written:

- **`draft`**: proposed, not decided. It is changed freely and nothing is held to it. A draft that is not accepted is deleted.
- **`accepted`**: decided. A draft is accepted when it meets [the acceptance criteria](review/CRITERIA.md), which a review checks one by one.

Every `SPEC.md` holds every section of its template, in order, and a section with nothing to say is left empty.

**How a rule is written.** A rule gives a form whole, the way a drawing gives a part's dimensions and not only its material. What a name, a spelling, a field or a layout may be is a grammar or a table, and the prose beside it says what each part means. A rule says what a thing is. It is not written against the one input that raised it: that input is a case, and why the form is what it is goes in a **Note.**

**What a sentence claims.** A spec is read by whoever will hold work to it, so each sentence shows what it is: something the work must do, the reason for it, or what the reason rests on. What Forge decided is stated as certain, because deciding made it so. What Forge learned and did not decide, by measuring, by observing something it does not control, by being told, is stated with the certainty it has and no more, with enough of where it came from that a reader can judge how far it reaches. Nothing that was only observed stands where a requirement belongs. A number in a requirement is one the work meets on every machine, so what the machine decides, how long a thing takes or how much memory it holds, is not written as one: a requirement on cost says how the cost grows, a reason that rests on cost gives it against another way's, as a ratio, and what was read off one machine is kept outside the spec.

**Supplement or supersede.** An accepted spec is supplemented in place while what it decides stays as it was: its prose made clearer, its resources added to or corrected. Where it has cases, that means every case keeps its answer. A change to what it decides is not a supplement. It is a new spec that replaces the old one whole and says so on the line after its status, `Supersedes: <KEY>, <KEY>`, naming specs of any series. Nothing replaces part of a spec. A spec is superseded when an accepted spec names it under `Supersedes`, and when that spec is accepted, the superseded one says so on its own head, `Superseded-By: <KEY>`, so whoever opens it sees at once that it no longer holds. Its text is not touched. The two always agree: a spec writes `Superseded-By` exactly when accepted specs name it under `Supersedes`, and names each of them once. Until Forge's first release, an accepted spec is changed in place even when what it decides moves.

**Release.** When Forge is released, each spec accepted since the release before says on its head which release it entered, `Release: <release>`, so whoever opens it sees when its rules began to hold. The line is written when the release is cut, and a draft has none. The repository's tags stay the record of what each release held, and a spec stopped holding at the `Release` of the spec that superseded it.

A draft makes the changes it needs in accepted specs beside it, before it is reviewed: a supplement in place, and a spec whose decision moves named under its `Supersedes`. The review reads the draft with those changes.

Forge as it stands is every accepted spec that no accepted spec supersedes, the live set. Which specs those are is worked out from the heads and never written down. The specification is kept the way spec-series keeps one, and its tools check and write what this page decides without judgement.

Whoever writes a program or a screen for the inbox or the mailbox reads SERVICE and needs no more. Whoever adds to Forge begins with FORGE-1 and SERVICE-1, which say where a new thing belongs.

## Conformance

A spec may be measured. Where its rules can be checked, its cases hold them, and whether the work conforms is a fact a run prints and never a judgement. Where they cannot be checked, the review judges the spec by its text alone.

**must / must not** are requirements. **refuses** means the implementation raises an error naming what was wrong and produces nothing else: no partial result, no best guess.

**Note.** A paragraph opening with **Note.** is not a requirement. It says what a rule is for, what an implementation is likely to get wrong, or what the rule would cost written another way. It may give the evidence a rule rests on, with the conditions it was gathered under. Removing every one of them removes nothing the work is held to, and no case measures one.

The cases are the rules written as data, each in a file `<name>.case.yaml` in the `conformance/` of its spec. A case has a name, found nowhere else in the specification, a note saying which rule it measures and how, a daemon of its own, and steps. Each step does one thing to the daemon as any client would, over its socket or by the command line, and says what has to come of it: an answer, or a refusal by its type. One case breaks one rule. The words of a refusal and of whatever else is said to a person are not measured, beyond that they name what was wrong where a rule asks it. An implementation that pins a version of this specification conforms to it when it passes the cases of every live spec at that version.

What says where a thing belongs, FORGE-1 whole and the first of SERVICE-1, is judged by its text alone. Every other rule is measured, and one that no case can hold says why in a **Note.** What the tests of the repository hold beside the cases, how the parts of the program do their work, is the implementation's.

### What a case writes

| key | |
|---|---|
| `name`, `note` | the name, and which rule is measured and how |
| `shipped` | `true` where the workflows and the policies that come with Forge are in `document/` and `policy/` |
| `files` | the files under the home of the instance, the text of each at its path. `document/` is the working directory and `policy/` holds the policy, by which `system:admin` may start everything where neither the case nor what is shipped says more |
| `executables` | files as well, written as programs |
| `config` | `config.toml`. Left out, it declares one backend, `claude`, that is `<agent>` |
| `environment` | variables of the daemon and of the commands beside those every instance has |
| `stopped` | `true` where the daemon begins only at a `restart` |
| `steps` | what is done, in order |

A step does the one of these it writes:

| key | what it does | what comes of it |
|---|---|---|
| `call`, with `params` | sends a request under the method | the line that answers |
| `send` | sends a line as it is | the line that answers |
| `run`, with `input` | runs `forge` with the arguments, and the input at its standard input | `exit`, `output` and `error`, and `json`, the output read as JSON |
| `from` | reads from what was opened under the name | the next line |
| `seek` | the same | the next line that is as expected, passing over the others |
| `tell`, with `text` | writes a line to the standard input of a command opened under the name | |
| `close` | closes what was opened under the name | |
| `read` | reads the file at the path under the home | its text |
| `write` | writes files as `files` does | |
| `restart` | ends the daemon and starts it again: asked to end where it is `true`, and with no time for anything where it is `killed` | |

And beside it:

| key | |
|---|---|
| `as` | the token spoken with: the daemon's first, `system:admin`, where left out, and none where null |
| `open` | a name under which the connection of a `call`, or the command of a `run`, stays open |
| `expect` | what has to come of it |
| `within` | the seconds for which the step is done again until what comes of it is as expected |
| `keep` | names for parts of what came of it, each at a dotted path |

A name in angle brackets stands for what is kept under it, in a request and in an expectation, and five stand everywhere: `<home>`, `<forge>`, `<inbox>`, `<mailbox>` and `<agent>`, a program that answers as `claude` does and calls no model.

An expectation is a value, and each field it writes has to be there, whatever others are. A tag says otherwise:

| tag | what is expected |
|---|---|
| `!only {…}` | these fields and no other |
| `!holding […]` | a list that has something like each of these |
| `!matching text` | a text the regular expression is found in |
| `!other text` | anything but the text |
| `!present` | anything, null included |
| `!absent` | no such field, no such file, or that nothing more will come |
