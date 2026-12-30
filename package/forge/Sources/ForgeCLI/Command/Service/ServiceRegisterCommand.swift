//
//  ServiceRegisterCommand.swift
//  ForgeCLI
//
//  Created by JSilver on 8/9/26.
//

import ArgumentParser
import Foundation
import Forge

struct ServiceRegisterCommand: ParsableCommand {
    // MARK: - Property
    static let configuration = CommandConfiguration(
        commandName: "register",
        abstract: "Register the current process as a service (dumb pipe co-process).",
        discussion: """
            Long-lived co-process: the stdio↔socket adapter a managed
            service runs so it never touches the socket itself. It connects
            and registers exactly once; resilience is not its job. The
            daemon's supervisor owns every restart decision: any failure
            here (connect refused, register rejected, connection lost) is a
            fail-fast exit(1), which the parent service should treat as
            fatal: it exits, and the supervisor respawns the whole service.
            The bearer token comes from FORGE_ACCESS_TOKEN / --token (a
            supervisor-minted, spawn-scoped token).

            STDOUT  one JSON line per incoming frame: a `service.message`
                    (kind / message_id / payload / envelope), or a
                    `service.message_cancelled` (kind / message_id) for one
                    whose answer no one waits for any more. Pass over a kind
                    you do not know. Other RPC envelopes (register ack, ack
                    responses) are not emitted.

            STDIN   one JSON line per ack:
                        { "message_id": "...", "result": { ... } }
                        { "message_id": "...", "error": { ... } }
                    forge wraps it into a `service.ack` RPC on the
                    same connection.

            Exits 0 once stdin has ended and the daemon has every ack, 1 on
            any connection or registration failure, or where it is not done
            10 seconds after stdin ended or stdout was closed.
            """
    )
    
    @OptionGroup var global: GlobalOptions
    
    @Argument(help: "Service name to register (e.g. `slack`).")
    var name: String
    
    @Option(help: "Call schema as a JSON object (advertised via `forge service list`).")
    var schema: String?
    
    // MARK: - Initializer
    // MARK: - Public
    func run() throws {
        let client = Client(global, context: "service register")
        let schemaObject = schema.map { value in JSONValue(objectArgument: value, flag: "--schema") }
        let bridge = ServiceBridge(
            service: name,
            socketPath: client.socketPath,
            schema: schemaObject,
            token: client.token
        )
        
        bridge.run()
    }
    
    // MARK: - Private
}
