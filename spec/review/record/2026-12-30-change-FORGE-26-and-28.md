# 2026-12-30 change

Scope FORGE-28, which supersedes FORGE-25, and what changed with it in FORGE-20 and FORGE-26: what becomes of a service that ends by itself, what a daemon tells of itself and of what is missing, `forge status --wait`, and the cases that came with them. Verdict: accept, after one round of fixes. No reviewer read the fixes.

One reader read what changed and answered where the rules leave an answer open, contradict each other or go unmeasured, and where a case asks for more than they say. The criteria were not answered one by one. What was accepted under FORGE-25 stands word for word but for what a daemon tells, its cases with it, and was not read again. FORGE-26 is in no release, so it was changed in place.

- **FORGE-26-5**, C1, deferred: no case holds what waits for a service that comes to be `waiting` meanwhile. The moment between is the program's.
- **FORGE-26-6**, C1, deferred: no case holds a service that was registered, lost its connection and has run without one for 10 seconds, nor one that is `failed` as a reload changes its table.
- **FORGE-20-1**, C1, deferred: no case holds how long `forge status --wait` waits where no daemon answers.
