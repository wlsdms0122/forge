//
//  ServiceShutdownCommand.swift
//  ForgeCLI
//
//  Created by JSilver on 8/9/26.
//

import ArgumentParser
import Foundation
import Forge

struct ServiceShutdownCommand: ParsableCommand {
    // MARK: - Property
    static let configuration = CommandConfiguration(
        commandName: "shutdown",
        abstract: "Stop a managed service (SIGTERM, then SIGKILL after 5s).",
        discussion: """
            The stop is volatile: until `run`, no `send` starts the service,
            and on the next daemon boot `auto_spawn` and `spawn_on_send` in
            the toml are the truth again.
            """
    )
    
    @OptionGroup var global: GlobalOptions
    
    @Argument(help: "Service name.")
    var name: String
    
    @Flag(help: "Emit JSON.")
    var json: Bool = false
    
    // MARK: - Initializer
    // MARK: - Public
    func run() throws {
        let client = Client(global, context: "service shutdown")
        
        client.call("service.shutdown", ["name": .string(name)]).printResult(json: json)
    }
    
    // MARK: - Private
}
