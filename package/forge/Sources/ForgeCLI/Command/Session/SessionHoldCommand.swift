//
//  SessionHoldCommand.swift
//  ForgeCLI
//
//  Created by JSilver on 12/9/26.
//

import ArgumentParser
import Foundation
import Forge

struct SessionHoldCommand: ParsableCommand {
    // MARK: - Property
    static let configuration = CommandConfiguration(
        commandName: "hold",
        abstract: "Hold a kept session while a command runs, or until interrupted.",
        discussion: """
            Waits in the session's line like an `invoke` and holds the session
            once its turn comes. Invokes that name the session meanwhile wait
            behind it. Use it to open the backend's conversation from outside,
            for example a Claude Code session on the id `forge session show`
            prints.

            With a command after `--`, runs it once the session is held and lets
            the session go when it exits. A termination signal goes on to the
            command, and the exit status is the command's:

              forge session hold review -- claude --resume <session_id>

            Without one, holds the session until Ctrl-C or the terminal closes,
            while the conversation is opened elsewhere:

              forge session hold review

            The hold lives as long as this process and the daemon: if the daemon
            stops, the hold goes with it. A command keeps running with a note on
            stderr; without one, this process fails.
            """
    )

    @OptionGroup var global: GlobalOptions

    @Argument(help: "Session name.")
    var name: String

    @Argument(parsing: .postTerminator, help: "The command to run while the session is held, after `--`.")
    var command: [String] = []

    // MARK: - Initializer
    // MARK: - Public
    func run() throws {
        let client = Client(global, context: "session hold")
        let connection = SessionHoldConnection(client, name: name, command: command)
        
        if case let .ok(result) = client.send("session.show", ["name": .string(name)]),
            let session = result["session"],
            let holder = SessionHolderLabel(session) {
            Self.report("'\(name)' is held by \(holder.text); waiting")
        }
        
        if case let .err(type, message) = connection.take() {
            client.fail(type: type, message: message)
        }

        guard !command.isEmpty else {
            Self.report("holding '\(name)'; Ctrl-C lets it go")
            connection.wait()
            client.fail(type: "ClientError", message: "the daemon went away, and the hold on '\(name)' with it")
        }

        let relay = SignalRelay()
        let child = ChildProcess(command)
        
        relay.running(child.pid)
        connection.watch {
            Self.report("the daemon went away, and the hold on '\(name)' with it; the command keeps running")
        }
        
        throw ExitCode(withExtendedLifetime(relay) { child.wait() })
    }
    
    // MARK: - Private
    private static func report(_ message: String) {
        FileHandle.standardError.write(Data(("forge session hold: " + message + "\n").utf8))
    }
}
