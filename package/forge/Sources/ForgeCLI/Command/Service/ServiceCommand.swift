//
//  ServiceCommand.swift
//  ForgeCLI
//
//  Created by JSilver on 8/8/26.
//

import ArgumentParser
import Foundation

struct ServiceCommand: ParsableCommand {
    // MARK: - Property
    static let configuration = CommandConfiguration(
        commandName: "service",
        abstract: "Control managed services, and inspect, register and call registered services.",
        discussion: """
            A service (e.g. `slack`) is a process that implements a capability
            forge itself does not. forge supervises managed services: they are
            declared in `config.toml` `[service.<name>]`, spawned by the
            daemon (auto_spawn, spawn_on_send or `run`), monitored, and
            restarted with backoff when they crash.

            CONTROL    run / shutdown / restart / status
            INSPECT    list / describe  (registered services' schemas)
            CALL       send             (hand a payload to a service)
            INTERNAL   register         (the bridge a spawned service runs)
            """,
        subcommands: [
            ServiceRunCommand.self,
            ServiceShutdownCommand.self,
            ServiceRestartCommand.self,
            ServiceStatusCommand.self,
            ServiceListCommand.self,
            ServiceDescribeCommand.self,
            ServiceRegisterCommand.self,
            ServiceSendCommand.self
        ]
    )
    
    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}
