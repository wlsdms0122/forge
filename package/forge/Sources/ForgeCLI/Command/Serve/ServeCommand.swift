//
//  ServeCommand.swift
//  ForgeCLI
//
//  Created by JSilver on 8/8/26.
//

import ArgumentParser
import Forge
import Foundation

struct ServeCommand: AsyncParsableCommand {
    // MARK: - Property
    static let configuration = CommandConfiguration(
        commandName: "serve",
        abstract: "Run the LLM invocation daemon over a Unix socket.",
        discussion: """
            `forge serve` runs a long-running supervisor that owns LLM
            backends (e.g. claude), workflow execution, schedules, and the
            ACL gate for every dispatch. Clients (admin, runner, agent
            subprocesses) talk to it via line-delimited JSON-RPC over a
            Unix socket.

            SOCKET DISCOVERY (clients compute the same path, config-free)
                serve binds <instanceHome>/forged.sock, where instanceHome =
                <XDG_CONFIG_HOME|~/.config>/forge/<instance> and instance =
                --instance > FORGE_INSTANCE > "default". The socket is determined
                purely by the instance: NOT a config key, not overridable; config
                (`--config`) only locates the daemon's settings/data. Refuses to
                start if a live daemon of the instance already runs.

            CONFIG PRECEDENCE (serve only; clients never read config)
                One file is read: the --config file, or else
                <instanceHome>/config.toml. A value in that file wins over
                FORGE_* env, which wins over defaults; env fills only a key the
                file leaves unset (or, for a [pool] or [session] key, sets to a
                number that is not positive).
                A --config path with no file behind it fails serve; with no
                --config, <instanceHome>/config.toml is read if it is there.
                PATH ANCHORING: a relative path written in the toml resolves
                against the toml's directory; unspecified directories/logs default
                under instanceHome. state·socket are instance-owned.

            CONFIG SCHEMA (everything optional; convention defaults shown)
                [directory]  working (default `<instanceHome>/document`) is
                        where a relative workflow or file path resolves; an
                        absolute path is used as written. policy defaults
                        to `<instanceHome>/policy`. package, the folder the packages
                        are in, defaults to `lib/forge/package` beside the folder
                        of the binary. A relative value resolves against the
                        toml's directory.
                        (state is instance-owned at `<instanceHome>/state`,
                        not configurable.)
                [log]   jsonl · error · maximum_bytes (default 50 MiB). Default under
                        `<instanceHome>/log`.
                [pool]  maximum_concurrent_steps (default 10): leaf-step concurrency cap.
                        maximum_active_runs (default 256): concurrent registered-run cap.
                [session]  default_model: `<provider>` or `<provider>:<model>` used
                        when an invoke opens a new session without a model.
                        context_limit: the conversation size, in tokens, past
                        which a session is compacted before its next turn.
                        cold_compact_floor: the same once the backend's cache of
                        the conversation has expired. Neither has a default: a
                        size left out leaves the conversation to the backend.
                        retention_days (default 7): how long a session no invoke
                        uses is kept.
                        compaction_prompt: a file holding the prompt Forge's own
                        compaction asks a conversation for its summary with, in
                        place of the one the binary ships.
                [provider.<name>]   configured backends; `kind` = \(BackendKind.allCases.map(\.rawValue).joined(separator: "|")).
                        CLI kinds take `executable` (default: the CLI on PATH);
                        openai-compat requires `endpoint`. A provider without a known
                        kind or a required setting, or with a setting its kind
                        does not read, is skipped with a warning.
                        Silent → a single `claude` of that kind. Declaring any
                        drops that default, so list `claude` explicitly alongside others.
                        Secrets via env FORGE_PROVIDER_<NAME>_API_KEY only.
                [permission.<name>]  what a permission of that name is on each kind of
                        backend, an array of strings under the kind: for a CLI kind
                        the arguments added to its command, for openai-compat the
                        patterns of the commands that may run (["*"]: every one).
                        read, write and full ship with the binary; a kind written
                        under one of them replaces that kind alone. An option Forge
                        writes itself fails serve.
                [service.<name>]    managed child processes, beside those of the packages:
                        command (argv) · working_directory · environment · auto_spawn · spawn_on_send · log_file.
                        One starts with the daemon, and with `spawn_on_send = true` by the
                        first `send` to it instead.
                        A block without `command` is skipped with a warning.
                [schedule.<name>]  a schedule that is there for as long as it is written:
                        workflow · every, or at · days · timezone · inputs · concurrency,
                        as `forge schedule create` takes them. One that gives no schedule
                        is skipped with a warning.
                [package.<name>]  `enabled = false` turns off the package of that name: a folder
                        of workflows, services and schedules that ships with forge or was put
                        beside those that do. Its workflows are called `<name>:<path>`, and
                        its services and schedules are there without a table. One that does not read is
                        skipped with a warning.
                [interceptors] logging (default true).
                A key outside this schema, or a value of another type than its
                key takes, fails serve (and `forge reload`) naming the table.
                Inspect the resolved values + their source with `forge status`.

            CONFIG RELOAD
                The file is read as the daemon starts and at each `forge reload`,
                which puts in force [provider.*], [permission.*], [service.*], [schedule.*],
                and of [session] default_model, context_limit, cold_compact_floor
                and compaction_prompt. The rest waits for a restart. FORGE_* env is
                what the daemon was started with.

            FILES
                <instanceHome>/forged.sock      Unix socket (RPC entry).
                <instanceHome>/forged.lock      held by the instance's one daemon.
                <instanceHome>/runtime.json     self-record (pid, instance, socket,
                                               resolved paths). Written on boot,
                                               deleted on clean shutdown: a
                                               down/crashed-daemon diagnostic
                                               (clients discover via instance, not this).
                <state_directory>/             what outlives a restart: schedules,
                                               named agent sessions,
                                               service pid files and logs, the
                                               fire and enabled ledgers.
                <log_jsonl>                    structured JSONL event log.
                <error_log>                    stderr / traceback log.

            RPC METHODS
                Every method, its params, result shape, and the token it
                demands, is written in spec/engine (FORGE-19, Methods). The
                client subcommands (`forge workflow`, `schedule`,
                `resource`, `policy`, `token`, `service`, `status`, `reload`)
                cover the same surface from a terminal.

            SIGNALS
                SIGINT, SIGTERM    graceful shutdown (drains in-flight RPCs).

            EXIT STATUS
                0   Clean shutdown.
                1   Boot failure (config load, socket bind, etc.).
                64  Argument parse error.
            """
    )
    
    @Option(
        name: [.short, .long],
        help: "Path to config.toml; it must exist (default: <instanceHome>/config.toml, read if present)."
    )
    var config: String?
    
    @Option(
        help: "Instance name; binds the socket at <XDG_CONFIG_HOME|~/.config>/forge/<name>/ (default: default)."
    )
    var instance: String?
    
    // MARK: - Initializer
    // MARK: - Public
    func run() async throws {
        do {
            try await Server.run(configPath: config, instance: instance)
        } catch {
            FileHandle.standardError.write(Data("forge serve: \(error)\n".utf8))
            
            throw ExitCode(1)
        }
    }
    
    // MARK: - Private
}
