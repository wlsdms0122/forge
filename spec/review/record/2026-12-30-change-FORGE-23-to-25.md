# 2026-12-30 change

Commit `e123593f`. Scope FORGE-23, FORGE-24, FORGE-25. Verdict: accept, after two rounds of fixes. Every no below is against what was accepted before this change and stands in it word for word.

FORGE-23 supersedes FORGE-10, FORGE-24 supersedes FORGE-22 and FORGE-25 supersedes FORGE-18. The first round read FORGE-23 and FORGE-24, and the second FORGE-25 and the fixes of the first. Each read a commit that was rewritten since to hold the fixes. No reviewer read the fixes of the second round, which are a sentence of FORGE-24 and four cases.

| criterion | answer | evidence |
|---|---|---|
| A1 | yes | the Motivations. FORGE-25 changes the names of two kinds, and says why under Alternatives considered |
| A2 | yes | an outcome is decided as the turn of a fire comes, whatever it waited for. A key of a permission is a kind for every provider |
| A3 | yes | no spec of the three names a service |
| A4 | yes | a time that passes without a daemon, a call before its tool runs and the start of a daemon are no workflow's |
| A5 | yes | no Motivation names who asked |
| B0 | yes | lint |
| B1 | no | FORGE-23-1, FORGE-25-3 and FORGE-25-4. Yes for what changed, after the fixes: a fire that waits as the daemon ends or as another replaces it, and the line ends about a returned text |
| B2 | yes | no live spec has an old name of a kind or a link to a superseded spec |
| B3 | yes | a kind has one name, and the old ones are refused as any that is not there |
| B4 | yes | a fire that waited is asked of the policy and the limits as its turn comes |
| B5 | no | FORGE-25-10. Yes for what changed, after the fixes |
| B6 | no | FORGE-25-1 and FORGE-25-5 |
| B7 | no | FORGE-25-1 and FORGE-25-3 |
| B8 | yes | what was seen of `claude` and `codex` stands in Notes |
| C1 | no | FORGE-25-6 and FORGE-25-7. Yes for what changed, after the fixes |
| C2 | no | FORGE-25-5. Yes for what changed, after the fixes: the case of a lost fire leans on no command that outlives its daemon, and that of a replaced one waits for the end of the third run |
| C3 | yes | after the fixes: a daemon that is asked to end beside one that is killed, and a provider that goes by the name of another kind |
| C4 | yes | after the fixes: a denied slot in the log, a daemon that ends while a fire waits |
| C5 | yes | every case passes on the build of this commit |
| D1 | yes | the whole suite passes before the change, at `4899e5db`, and after it |
| D2 | yes | lint |
| E1 | no | the majors deferred below |
| E2 | yes | lint |
| E3 | no | FORGE-23-1 |

- **FORGE-23-1**, B1, owner: whether a run of a schedule that was deleted is the one before to a schedule made again under its id, while it still goes. By the id, a schedule that skips skips, and the same work does not overlap. By the schedule, it starts, as one that has started nothing. The reference implementation goes by the id, as it did under FORGE-10.
- **FORGE-25-1**, B7, deferred: the text of a provider, a permission and a service among the `values` of `daemon.status` is spelled by cases and not by the spec.
- **FORGE-25-2**, B1, rejected: whether `*` beside other patterns is every command. `["*"]` is the whole array, and in a pattern a `*` that is first is refused, so the text decides.
- **FORGE-25-3**, B7, deferred: the name of a `[permission.<name>]` table has no form, where those of a provider and a service have one.
- **FORGE-25-4**, B1, deferred: whether a setting of a provider that is empty is as one left out. The reference implementation skips a provider whose `endpoint` is.
- **FORGE-25-5**, C2, deferred: cases read the blanks and the order of fields in JSON, which no spec gives.
- **FORGE-25-6**, C1, deferred: no case holds the instance `default`, a file `--config` names, what is said of a skipped table on standard error, two names that differ in case, an empty word in a pattern, a `FORGE_BOOTSTRAP_FD` that is no number, or a service that a reload adds, changes or takes away.
- **FORGE-25-7**, C1, deferred: a Note says no case can hold `DaemonShuttingDown`. A command that starts a run as it is told to end might, which nobody has run.
- **FORGE-25-10**, B5, deferred: that another spelling of one of Forge's options is not looked for stands in a Note, and it is a rule.
