//
//  HookCommand.swift
//  ForgeCLI
//
//  Created by JSilver on 12/1/26.
//

import ArgumentParser
import Foundation
import Forge

struct HookCommand: ParsableCommand {
    // MARK: - Property
    // The one exit code a backend blocks a tool on.
    private static let blocking: Int32 = 2

    static let configuration = CommandConfiguration(
        commandName: "hook",
        abstract: "Answer a backend's hook from the daemon (internal).",
        discussion: """
            What the daemon has an agent backend run as its hook around a
            tool, where an `invoke` brings a `tool_start` or a `tool_end`
            handler. It hands the hook's input to the daemon, waits for the
            handlers, and writes and exits as the daemon answers. Nothing
            else runs it: the name is the daemon's, given for one agent
            process and gone with it.

            STDIN   the hook's input, as the backend writes it.
            STDOUT  the hook's output, as the backend reads it.

            Exits as the daemon answers, and 2 where it could not ask: no
            token, no daemon, or a name no process waits under. 2 is the
            code a backend blocks the tool on, so a hook that could not ask
            does not let the tool through.
            """
    )

    @OptionGroup var global: GlobalOptions

    @Argument(help: "The name the daemon gave the agent process's hooks.")
    var name: String

    // MARK: - Initializer
    // MARK: - Public
    func run() throws {
        let token = global.token ?? ProcessInfo.processInfo.environment["FORGE_ACCESS_TOKEN"] ?? ""

        guard !token.isEmpty else { block("no token: the hook runs with FORGE_ACCESS_TOKEN set") }

        let socketPath: String

        do {
            socketPath = try Instance.clientSocket(instance: global.instance)
        } catch {
            block("\(error)")
        }

        let input = FileHandle.standardInput.readDataToEndOfFile()

        guard
            let object = try? JSONSerialization.jsonObject(with: input),
            let payload = try? JSONValue(jsonObject: object)
        else {
            block("the hook's input is not JSON")
        }

        let result = RPC.call(
            socketPath: socketPath,
            method: "hook.call",
            params: ["token": .string(token), "hook": .string(name), "payload": payload]
        )

        guard case let .ok(reply) = result else {
            if case let .err(_, message) = result { block(message) }

            block("the daemon did not answer")
        }

        let output = reply["output"]?.stringValue ?? ""
        let exitCode = Int32(reply["exit_code"]?.intValue ?? Int(Self.blocking))

        // A backend reads what a hook that exits 0 wrote to stdout, and what
        // any other wrote to stderr.
        let stream = exitCode == 0 ? FileHandle.standardOutput : FileHandle.standardError

        stream.write(Data(output.utf8))

        throw ExitCode(exitCode)
    }

    // MARK: - Private
    private func block(_ message: String) -> Never {
        die("hook: \(message)", code: Self.blocking)
    }
}
