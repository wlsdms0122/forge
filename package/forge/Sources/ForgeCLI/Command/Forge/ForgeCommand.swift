//
//  ForgeCommand.swift
//  ForgeCLI
//
//  Created by JSilver on 8/9/26.
//

import ArgumentParser
import Forge
import Foundation

@main
struct ForgeCommand: AsyncParsableCommand {
    // MARK: - Property
    static let configuration = CommandConfiguration(
        commandName: "forge",
        abstract: "Forge: LLM invocation daemon and its client, in one binary.",
        discussion: """
            forge has two faces in one executable:

                forge serve   run the daemon: LLM backends, workflow
                              execution, schedules, the ACL gate for every
                              dispatch. long-running.
                forge workflow / schedule / session / provider /
                forge resource / service / status / reload / policy / token
                              client subcommands. speak line-delimited
                              JSON-RPC over the daemon's Unix socket, the
                              single surface for using forge. nothing else
                              opens the socket directly.
                forge hook    what the daemon has an agent backend run as
                              its hook around a tool. internal.

            The client side serves both workflow subprocesses (LLM agents,
            shell steps) and people at a terminal. At a terminal you need no
            token: a request without one, from the user the daemon runs as,
            is that of whoever runs the instance, and may do everything. What
            a workflow or a service starts is given a token in
            FORGE_ACCESS_TOKEN, asks as that workflow or service, and may
            start what the policy grants it. `token issue` makes one for
            anybody else.

            SOCKET DISCOVERY
                The socket is <instanceHome>/forged.sock, where instanceHome =
                <XDG_CONFIG_HOME|~/.config>/forge/<instance> and instance =
                --instance > FORGE_INSTANCE > "default". serve binds it; a client
                without --instance honors FORGE_SOCKET first (a spawned child
                reaches its exact daemon). The client never reads config;
                config (--config) is a `serve`-only input.

            ENVIRONMENT
                FORGE_INSTANCE          default instance name when --instance is
                                        omitted; selects which daemon socket.
                FORGE_SOCKET            exact socket path for a client to connect
                                        (skips instance derivation). Injected into
                                        spawned subprocesses by the daemon.
                FORGE_ACCESS_TOKEN      the token to speak with (--token
                                        overrides it). Injected into spawned
                                        subprocesses by the daemon. Unset, you
                                        ask as whoever runs the instance; an
                                        empty one is refused.

            EXIT STATUS
                0   Success.
                1   The command itself failed: `serve` could not boot (config
                    included), `service register` could not register or lost
                    the daemon, `policy check` denied, `workflow check` found
                    a failing file.
                4   The request could not be formed: an empty token, a bad
                    JSON option, conflicting flags, an unusable instance or
                    socket path.
                5   The call failed: the daemon returned an RPC error or could
                    not be reached, or `service describe` named a service that
                    is not registered.
                6   RPC rejected for a stale or invalid token. Reissue it.
                64  Argument parse error.

                The code reports the call, not the work it started: a dispatched
                run that fails still exits 0, with the failure in the result.
            """,
        version: Version.current,
        subcommands: [
            ServeCommand.self,
            WorkflowCommand.self,
            ScheduleCommand.self,
            SessionCommand.self,
            ProviderCommand.self,
            ResourceCommand.self,
            ServiceCommand.self,
            StatusCommand.self,
            ReloadCommand.self,
            PolicyCommand.self,
            TokenCommand.self,
            HookCommand.self
        ]
    )
    
    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}
