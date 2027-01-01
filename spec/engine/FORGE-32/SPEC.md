# FORGE-32: Provider status

Status: accepted
Release: 0.20.0

## Summary

`provider.status` reports what each configured backend can say about its installation, its login, and its remaining quota. Forge reads and reports these states without choosing between providers, pausing work, or managing accounts.

## Motivation

A person, a user interface, or a workflow often needs to know whether a configured backend is installed, signed in, and has quota left. A caller outside the daemon cannot read this uniformly: `claude` emits rate-limit events only inside the turn stream that Forge itself reads, while probing commands such as `agy usage --json` take seconds and would spawn duplicate work if every caller ran them independently. Holding one read-only method on the daemon lets every client see the same normalized shape while sharing cached probe results and never exposing account email addresses or organization identifiers.

## Rules

### Asking for status

`provider.status` is a unary method that requires a token or the instance owner, as [FORGE-29](../FORGE-29/SPEC.md#what-each-may-ask) says for methods every principal may ask.

| field | |
|---|---|
| `name` | optional string; the name of a configured provider. Left out or null, all configured providers are answered, sorted by `name` |

- A `name` that is no string or is empty refuses the request with `ProtocolError`.
- A `name` that names no configured provider refuses the request with `BackendNotRegistered`.

### The answer

The answer is an object with one field, `providers`, a list of objects sorted by `name`:

| field | |
|---|---|
| `name` | the provider's configured name |
| `kind` | the provider's [kind](../FORGE-28/SPEC.md#backends) |
| `installation` | the installation section |
| `login` | the login section |
| `quota` | the quota section |

Every provider carries all three sections, and every section carries a `state`:

| `state` | meaning |
|---|---|
| `known` | the section has been observed; `observed_at` and its value fields are present |
| `unknown` | the backend supports the section, and no observation has succeeded yet |
| `unsupported` | the backend does not report this section |

When a section's most recent probe fails, `error` stands beside the section's `state` and any last known value without replacing them:

| `error` field | |
|---|---|
| `code` | `timeout` (probe exceeded its limit), `failed` (command exited non-zero or returned an error status), or `unreadable` (output could not be parsed) |
| `message` | a single sanitized line describing the failure |
| `at` | [moment](../FORGE-19/SPEC.md#texts-and-moments) in UTC to the second when the failure occurred |

Every timestamp (`observed_at`, `expires_at`, `resets_at`, `at`) is ISO 8601 UTC to the second.

Section fields when `state` is `known`:

| section | field | |
|---|---|---|
| `installation` | `observed_at` | when the installation was observed |
| | `installed` | boolean; whether the executable was found |
| | `version` | version number token alone (e.g. `2.1.358`); omitted when `installed` is `false` |
| `login` | `observed_at` | when login state was observed |
| | `logged_in` | boolean |
| | `plan` | optional string; subscription plan in the backend's words, omitted when absent or not logged in |
| | `expires_at` | optional moment; omitted when absent or not logged in |
| `quota` | `observed_at` | latest moment a quota update was observed |
| | `groups` | list of quota groups |

Each entry of `quota.groups` has:

| field | |
|---|---|
| `name` | optional string; omitted where the backend does not name the group |
| `windows` | list of quota windows, ordered from shortest duration to longest, then lexically |

Each entry of `windows` has:

| field | |
|---|---|
| `window` | canonical duration label (`5h`, `7d`, ...), or the backend's label verbatim where none applies |
| `remaining` | optional number in `0.0...1.0`; omitted when unknown or once `resets_at` has passed |
| `resets_at` | optional moment |
| `observed_at` | optional moment; included only when it differs from `quota.observed_at` to the second |
| `native` | optional object of allowlisted backend-specific fields for this window; omitted when empty or once `resets_at` has passed |

### What each kind reports

A backend reports only the sections it adopts by capability:

| `kind` | `installation` | `login` | `quota` |
|---|---|---|---|
| `claude` | `claude --version` | `claude auth status --json` (`plan` is `planTier`, else `subscriptionType`) | passive from turn `rate_limit_event` frames; each window's `native` holds `status` alone |
| `agy` | `agy --version` | `unsupported` | `agy usage --json` |
| `codex` | `codex --version` | `unsupported` | `unsupported` |
| `openai-compat` | `unsupported` | `unsupported` | `unsupported` |

- Email addresses and organization names or identifiers must never appear in any answer, error message, or log emitted by status probing.
- An executable that cannot be started (exit 127) reports `installation` as `known` with `installed: false` and no `version`, and skips dependent `login` and active `quota` probes, leaving them `unknown`.
- For `claude`, `rate_limit_event` frames observed during a turn are recorded even when the turn subsequently fails with `BackendNonzeroExit` or another turn failure. Multiple events merge by window label.

**Note.** `codex` login and quota commands were not verified on a machine with `codex` installed when this spec was written, so `codex` reports `installation` alone until verified.

### Windows and resets

Known backend window names normalize to duration labels:

| backend label | normalized `window` |
|---|---|
| `five_hour`, `5h` | `5h` |
| `seven_day`, `weekly`, `7d` | `7d` |

Any other label is kept verbatim.

Where a backend reports used utilization `u`, `remaining` is `1 - u` clamped to `0.0...1.0`. When `resets_at` is at or before the current time and no newer observation has arrived, `remaining` and `native` are omitted while `resets_at` and `observed_at` remain.

### Freshness, concurrency, and errors

- Status state lives in memory only and is not persisted to `state/`.
- Active probes are cached per provider for 60 seconds: a request arriving within 60 seconds of the last completed probe returns the cached result without running probe commands; a request at or after 60 seconds probes again and waits for the result.
- Probing multiple providers runs them concurrently.
- Concurrent requests for a provider whose probe is already running share that single in-flight probe rather than starting another.
- Each probe command has a 10-second timeout; a command that exceeds it has its process group terminated and records an `error` with `code: "timeout"`.
- When an installation probe times out, dependent `login` and active `quota` probes are skipped for that check rather than waiting through a second timeout.
- A failed, timed-out, or unreadable probe keeps any previously known value for that section and attaches `error`; failure in one section or provider does not discard other sections or providers.

### Isolation and reload

- A turn whose `invoke` supplied a non-empty `env_extra` does not record passive quota into the provider's shared status.
- `daemon.reload` drops status for removed providers, discards status and cancels in-flight probes for providers whose backend configuration changed, and keeps cached status for unchanged providers.
- An in-flight turn started under a provider's previous configuration does not record passive quota after a reload changes that provider.

## Interactions

`provider.status` follows [FORGE-19](../FORGE-19/SPEC.md) for framing and errors and [FORGE-29](../FORGE-29/SPEC.md) for token access. Providers are configured and reloaded under [FORGE-28](../FORGE-28/SPEC.md), agent turns and `env_extra` are defined in [FORGE-35](../FORGE-35/SPEC.md), and `forge provider status [<name>] [--json]` is listed in [FORGE-36](../FORGE-36/SPEC.md).

## Alternatives considered

- **Merging provider status into `daemon.status`.** `daemon.status` is open without a token and polled every 0.1 seconds by `status --wait`; mixing slow backend probes and account state into it would leak login state and stall readiness checks.
- **Periodic background polling.** Running slow quota probes when nobody asks wastes resources and external rate limits.
- **Stale-while-revalidate and a `refresh` parameter.** A single-shot caller asking once would receive stale data and have to ask a second time; a single 60-second rule is simpler and predictable.
- **Persisting status under `state/`.** Status reflects live runtime state outside Forge; discarding it on restart keeps `state/` free of stale snapshots.
- **Maintaining a list of account environment variable names for `env_extra` isolation.** Wrapper executables can switch accounts using arbitrary variable names; skipping passive quota recording whenever `env_extra` is non-empty avoids a brittle list.
- **Estimating `remaining: 1.0` after `resets_at`.** External usage outside Forge is unknown, so omitting `remaining` avoids fabricating capacity while avoiding deadlock from keeping `0.0`.

## Notes

**Note.** No conformance case waits 60 seconds for cache expiry or 10 seconds for a probe timeout; both boundaries are held by unit tests with an injectable clock and short timeout. Skipping passive quota whenever `env_extra` is non-empty also skips turns that pass non-account variables; the next turn without `env_extra` updates quota again.
