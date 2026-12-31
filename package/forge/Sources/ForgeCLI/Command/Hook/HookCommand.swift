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
    private static let environmentVariable = "FORGE_HOOK"
    // The one exit code a backend blocks a tool on.
    private static let blocking: Int32 = 2

    static let configuration = CommandConfiguration(
        commandName: "hook",
        abstract: "Answer a backend's hook from the daemon (internal).",
        discussion: """
            What the daemon has an agent backend run as its hook around a
            tool, where an `invoke` brings a `tool_start` or a `tool_end`
            handler. It reads the hook's name from FORGE_HOOK, hands the
            hook's input to the daemon, waits for the handlers, and writes
            and exits as the daemon answers. Nothing else runs it: the name
            is the daemon's, given for one agent process and gone with it.

            ENVIRONMENT
                FORGE_HOOK  the name the daemon gave the agent process's hooks.

            STDIN   the hook's input, as the backend writes it.
            STDOUT  the hook's output, as the backend reads it.

            Exits as the daemon answers, and 2 where it could not ask: an
            empty token, a missing FORGE_HOOK, no daemon, or a name no
            process waits under. 2 is the code a backend blocks the tool on,
            so a hook that could not ask does not let the tool through.
            """,
        shouldDisplay: false
    )

    @OptionGroup var global: GlobalOptions

    // MARK: - Initializer
    // MARK: - Public
    func run() throws {
        guard
            let name = ProcessInfo.processInfo.environment[Self.environmentVariable],
            !name.isEmpty
        else {
            block("\(Self.environmentVariable) is not set")
        }

        let token = global.resolvedToken(orRefuse: block)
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

        var params: [String: JSONValue] = ["hook": .string(name), "payload": payload]
        params["token"] = token.map { token in .string(token) }

        let result = RPC.call(socketPath: socketPath, method: "hook.call", params: params)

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
