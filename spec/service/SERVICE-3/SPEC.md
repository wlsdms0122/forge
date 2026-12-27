# SERVICE-3: The inbox

Status: accepted
Superseded-By: SERVICE-4
Release: 0.14.0

## Summary

The inbox holds the questions programs ask a person, and hands the answer back to the one who asked and waits. It does not know what a question is about.

## Motivation

A run that needs a person's word has nowhere to show the question and no one to wait with it: the person may be asleep, at another machine, or in front of a screen the workflow has never heard of. With the question held in one place, whoever asks says it once, and any screen or terminal can answer.

## Rules

### What it takes

| payload | answer |
|---|---|
| `{"ask": {title, body?, choices, group?, subject?}}` | once a person answers, `{choice?, text?, remembered}` |
| `{"list": {}}` | `{revision, open, closed, remembered}` |
| `{"wait": {revision}}` | what `list` answers, once the revision is another than the one given |
| `{"answer": {id, choice?, text?, remember?}}` | `{}` |
| `{"forget": {group, subject?}}` | `{}` |

`title` is one line. `choices` is an array of `{id, title}`, each `id` once. With choices, an answer names one of them by its `id` and may add a `text`. With an empty array the answer is a `text`.

| | fields |
|---|---|
| a question in `open` | `id`, `group?`, `title`, `body?`, `choices`, `subject?`, `from`, `asked_at` |
| a question in `closed` | those, `outcome` and `closed_at`. Where `outcome` is `answered`, also `answer`, `answered_from` and `remembered`. The other `outcome` is `unanswered` |
| an answer in `remembered` | `group`, `subject`, `title`, `from`, `answer`, `answered_from`, `answered_at` |

`from` and `answered_from` are `{run_id, root_id?, origin}`, as Forge's envelope gives them. A caller outside every run has an empty `run_id` and no `root_id`.

`revision` moves with every change of what `list` answers, and with nothing else.

### Answering

- The first answer stands, and a later one is refused.
- An `answer` or a `forget` whose envelope names a run is refused, whichever run asked.

**Note.** So neither an agent nor anything it starts or schedules settles a question. This does not tell a person from a program that holds a token of its own.

### Remembering

- An answer given with `remember` is given again to each later question of the same `group` and the same `subject`, letter for letter. No person sees that question: it goes to `closed` with `remembered: true`.
- One of a question without a group or a subject cannot be remembered, and an `answer` that asks for it is refused.
- One that is none of the choices now offered is not given, and the question is open.
- `forget` drops the answer of the subject, or every one of the group where no subject is given.

### Closing

- A question is open for as long as someone waits for it. When the asker's run is cancelled, its `timeout` is over or its connection closes, the question is `unanswered`.
- One sent by a call that does not wait stays open until it is answered or the inbox restarts, and its answer goes to no one.
- A restart closes every open question as `unanswered`. The closed ones and the remembered answers stay.
- The latest 200 closed questions are kept.

## Interactions

## Alternatives considered

- **Leaving it to the asker to say that a question may be settled by a run.** An agent would then be one workflow away from giving itself permission.

## Notes
