# 2026-12-28 draft

Commit `39ad0b17`. Scope SERVICE-7, with FORGE-16 to 20. Verdict: accept, after a round of fixes.

FORGE-16 to 20 were read as the diff to the specs they supersede, FORGE-4, 9, 12, 13 and 15. FORGE-16 takes `path` where FORGE-4 took `content`, and the other four leave out what was told of jobs, which are the service's now. Every other sentence and case of theirs is as it was, and no reviewer read them whole. The table is of SERVICE-7.

| criterion | answer | evidence |
|---|---|---|
| A1 | yes | the Motivation: several writers at once, and a run that ends without having said so |
| A2 | yes | one table each of a job, its runs and its requests |
| A3 | yes | FORGE-1 gives what outlives a run to services, and no spec of the engine names this one |
| A4 | yes | what holds something between two askings is a service |
| A5 | yes | the Motivation names no caller |
| B0 | yes | lint |
| B1 | yes | after the fixes: an empty update, null, a parent that is not there, a reference written twice, the order and the numbers of a plan, the exits of the command |
| B2 | yes | after the fixes: what a job tells of a failure is the row FORGE-14 gives |
| B3 | yes | `parent_job` is written on the child alone |
| B4 | yes | a request is carried out whole or not at all |
| B5 | yes | read |
| B6 | yes | after the fixes |
| B7 | yes | the tables, and the highest number of an item |
| B8 | yes | after the fixes: what a file that does not read changes is said |
| C1 | yes | 51 cases, and a Note for each rule no case holds |
| C2 | yes | after the fixes: each refusal is matched by what was wrong |
| C3 | yes | an id of 250 characters and of 251, and `create` beside `update` |
| C4 | yes | a service that is down while the run ends |
| C5 | yes | every case passes, on the build of `d16aa3fa` |
| D1 | yes | the README and SERVICE-1 name three services |
| D2 | yes | accepted together with FORGE-17 to 20 |
| E1 | yes | twelve findings adopted. The probes showed four defects, which are mended |
| E2 | yes | lint |
| E3 | yes | the jobs of the daemon before are not read, and a Note says so |
