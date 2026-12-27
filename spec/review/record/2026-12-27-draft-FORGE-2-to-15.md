# 2026-12-27 draft

Commit `ce84067e`. Scope FORGE-2, FORGE-3, FORGE-4, FORGE-5, FORGE-6, FORGE-7, FORGE-8, FORGE-9, FORGE-10, FORGE-11, FORGE-12, FORGE-13, FORGE-14, FORGE-15, SERVICE-5, SERVICE-6. Verdict: accept, after a round of fixes.

| criterion | answer | evidence |
|---|---|---|
| A1 | yes | after the fixes: the Motivations of FORGE-2, 4, 5 and 11 say what each part is for |
| A2 | yes | after the fixes: `workflow check` has no branch of its own, and FORGE-14 says why a watch by a run is narrower |
| A3 | yes | no spec of FORGE names a service that ships or anything built on the engine |
| A4 | yes | FORGE-1 lists what is Forge's. For SERVICE-6, SERVICE-1 now says when a workflow comes with Forge |
| A5 | yes | no Motivation names who asked |
| B0 | yes | lint, and the rules of SERVICE-6 moved out of Interactions |
| B1 | yes | after the fixes: a timeout that is not positive, a default beside an optional type, JSON handed in, acks, fires that wait, moments and characters |
| B2 | yes | after the fixes: slots and timeouts are FORGE-3's, what a start carries is FORGE-14's, moments and characters are FORGE-13's |
| B3 | yes | after the fixes, but for FORGE-4-5, which is deferred |
| B4 | yes | a stream past the limit is refused in its answer |
| B5 | yes | after the fixes: what stood as a rule in a Note is a rule |
| B6 | yes | after the fixes: the first token, the id of a token, the workflows of SERVICE-5 |
| B7 | yes | after the fixes: the pattern of a permission, the parameters of `agent`, the options of `job` |
| B8 | yes | what was seen of `claude` and `codex` says so |
| C1 | yes | 766 cases, 73 of them for what the review found unheld. What none holds is in the Notes |
| C2 | yes | after the fixes: the refusals of SERVICE-5 and 6 read what was refused |
| C3 | yes | after the fixes: a timeout of 0, ids and names, the year 9999 |
| C4 | yes | a schedule at the limit, a session past a compaction of Forge's, a hook without its daemon |
| C5 | yes | every case passes on the reference implementation at this commit |
| D1 | yes | SERVICE-1 and CRITERIA say when a workflow comes with Forge |
| D2 | yes | none supersedes another |
| E1 | yes | 86 findings: 83 adopted, two of them in part, one deferred, one rejected, and one that no value could show |
| E2 | yes | lint |
| E3 | yes | what was left to the owner is judged, and FORGE-4-5 deferred |

- **FORGE-4-5**, B3, deferred: the path of a file is `content` to `resource`, and `path` to `locate`, `dispatch` and `resource.read`. Renaming it breaks workflows that are written, and keeping it leaves two names.
- **FORGE-3-6**, B5, rejected: `BackendNonzeroExit` for a command as for an agent. It says one thing of both, that a program ended badly, and one `catch` takes it.
- **FORGE-4-1**, B1, rejected in part: `BackendProtocolViolation` stays out of what a parent may catch. The backend and Forge then no longer understand each other, which another try would hide. FORGE-5 says what sets it apart from `MalformedOutput`.
- **FORGE-10-6**, B3, rejected in part: a schedule has its path as `workflow`, since among its own fields `path` would not say of what.
