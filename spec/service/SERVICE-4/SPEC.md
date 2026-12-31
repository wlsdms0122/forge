# SERVICE-4: The inbox

Status: accepted
Supersedes: SERVICE-3
Release: 0.15.0

## Summary

The inbox holds the questions programs ask a person, and hands the answers back. A question is asked, and its asker waits for the answer, or it is left, and the answer waits for whoever takes it. The inbox does not know what a question is about.

## Motivation

A run that needs a person's word has nowhere to show the question and no one to wait with it: the person may be asleep, at another machine, or in front of a screen the workflow has never heard of. With the question held in one place, whoever asks says it once, and any screen or terminal can answer.

Not every asker can wait. An agent that works through the night meets something only a person can decide, and has other work it could go on with. If a question lives only as long as the one who waits for it, the agent has to hold a run open until the morning, and a restart in between ends the run and closes the question: the person never sees it, and the agent goes on expecting an answer. So a question can also be kept for its own sake, and its answer with it.

## Rules

### What it takes

| payload | answer |
|---|---|
| `{"ask": {title, body?, choices, group?, subject?}}` | once a person answers, `{choice?, text?, remembered}` |
| `{"leave": {title, body?, choices, group, subject?}}` | `{id}`, once the question is kept |
| `{"take": {group}}` | `{answers, remaining}`: answers that wait under the group, the first given first, and how many still wait |
| `{"withdraw": {id}}` | `{}` |
| `{"list": {}}` | `{revision, open, answered, closed, remembered}` |
| `{"wait": {revision}}` | what `list` answers, once the revision is another than the one given |
| `{"answer": {id, choice?, text?, remember?}}` | `{}` |
| `{"forget": {group, subject?}}` | `{}` |

`title` is one line and not empty. `choices` is an array of `{id, title}`, each `id` once. With choices, an answer names one of them by its `id` and may add a `text`. With an empty array the answer is a `text` that is not empty, and names no choice. An answer that does not fit its question is refused, and the question stays open.

| | fields |
|---|---|
| a question in `open` | `id`, `group?`, `title`, `body?`, `choices`, `subject?`, `from`, `asked_at`, and `left`, a boolean, whether it was left or asked |
| a question in `answered`, which was left and whose answer waits | those, `answer`, `answered_from`, `answered_at`, `remembered`, and `revision`, the one the answer came with |
| a question in `closed` | those of `open`, `outcome` and `closed_at`. Where `outcome` is `answered`, also `answer`, `answered_from` and `remembered`, and for one that was left `answered_at` and `taken_from`, `closed_at` being when it was taken. The other `outcome` is `unanswered` |
| an answer from `take` | `id`, `title`, `body?`, `choices`, `subject?`, `from`, `asked_at`, `choice?`, `text?`, `remembered`, `answered_at` |
| an answer in `remembered` | `group`, `subject`, `title`, `from`, `answer`, `answered_from`, `answered_at` |

`from`, `answered_from` and `taken_from` are `{run_id, root_id?, origin}`, as Forge's envelope gives them. A caller outside every run has an empty `run_id` and no `root_id`.

`open` is in the order the questions came, `answered` in the order the answers did, and of `closed` and `remembered` the latest is last.

`revision` moves with every change of what `list` answers, and with nothing else.

### Answering

- The first answer stands, and a later one is refused.
- An `answer` or a `forget` whose envelope names a run is refused, whichever run asked.

**Note.** So neither an agent nor anything it starts or schedules settles a question. This does not tell a person from a program that holds a token of its own, or that has [dropped](../../engine/FORGE-29/SPEC.md#motivation) the one of its run.

### Remembering

- An answer given with `remember` is given again to each question of the same `group` and the same `subject`, letter for letter, that comes after it, whether either was asked or left. No person sees that question. One that was asked goes to `closed`, and one that was left to `answered`, with `remembered: true`. Its `answered_from` is who gave the answer first, and its `answered_at` when the question came.
- A question that is open as the answer is given stays open.
- An answer to remember takes the place of the one remembered before it.
- One of a question without a group or a subject cannot be remembered, and an `answer` that asks for it is refused.
- One that is none of the choices now offered is not given, and the question is open.
- `forget` drops the answer of the subject, or every one of the group where no subject is given. Where there is none to drop it is refused.

### A question that is asked

- It is open for as long as someone waits for it. When the asker's run is cancelled, its `timeout` is over or its connection closes, the question is closed as `unanswered`.
- One sent by a call that does not wait stays open until it is answered or the inbox restarts, and its answer goes to no one.
- It is closed as it is answered.

### A question that is left

- It is open until it is answered or withdrawn, whoever left it.
- Its answer waits in `answered`, under the question's `group`, until it is [taken](../SERVICE-9/SPEC.md#taking), in the order the answers came. The question is closed then.
- `withdraw` closes one that is open as `unanswered`. One that is already answered, and one that was asked, is refused.
- Whoever may call the inbox may withdraw any question that was left.

**Note.** `group` bundles questions and says nothing of who asked, so two askers that use one group take each other's answers. Whoever leaves a question that only they are to hear of uses a group of their own.

**Note.** Neither `take` nor `withdraw` settles a question. What a take hands over was answered from outside every run, and a question that was withdrawn has no answer.

### What is kept

- A restart closes every open question that was asked as `unanswered`. The ones that were left stay open, and `answered`, `closed` and `remembered` stay as they are.
- The latest 200 closed questions are kept, and every question that is open or answered.

## Interactions

The inbox wakes no one when an answer comes ([SERVICE-9](../SERVICE-9/SPEC.md#beside-the-engine)). `wait` tells whoever follows it, and `answered` holds what there is to take.

## Alternatives considered

- **Leaving it to the asker to say that a question may be settled by a run.** An agent would then be one workflow away from giving itself permission.

- **A question that waits by a mark on `ask`.** One word would then have two answers, the answer itself and an `id`, and which one comes would hang on a parameter.
- **Telling a question that is left by the call not waiting.** The envelope does not say whether the caller waits, and an answer that a caller stopped waiting for is not one that somebody will come for.
- **An answer read by its `id`.** Whoever left the question has to have kept the `id`, and an agent whose conversation was compacted, or started over, has not. The group is a name it knows.
- **Handing the answer to the mailbox.** It would arrive as a program's letter, and the weight of it is lost ([SERVICE-9](../SERVICE-9/SPEC.md#two-services)).
- **The inbox starting a run when an answer comes.** It would have to know whom to wake and be let start runs, and each agent wakes in its own way.

## Notes

**Note.** The number of closed questions that are kept is measured by no case. That of the letters in [SERVICE-2](../SERVICE-2/SPEC.md#taking) is, and the two are kept in one way.
