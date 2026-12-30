//
//  InboxCommand.swift
//  InboxCLI
//
//  Created by JSilver on 12/25/26.
//

import ArgumentParser
import ForgeService

@main
struct InboxCommand: ParsableCommand {
    // MARK: - Property
    static let configuration = CommandConfiguration(
        commandName: "forge-inbox",
        abstract: "Holds the questions programs ask a person, and hands the answers back.",
        discussion: """
            `serve` is the service, which a forge daemon runs. The others speak to
            it through `forge service send`, with the instance and the token the
            environment gives forge (FORGE_INSTANCE, FORGE_ACCESS_TOKEN).

            They run the `forge` that FORGE_BIN names, or the one on PATH, and
            exit with its status where the inbox was not reached or refused.
            """,
        version: packageVersion,
        subcommands: [
            ServeCommand.self,
            ListCommand.self,
            AnswerCommand.self,
            WithdrawCommand.self
        ]
    )
    
    // MARK: - Initializer
    // MARK: - Public
    static func main() {
        do {
            var command = try parseAsRoot()
            
            try command.run()
        } catch let failure as ServiceCallFailed {
            exit(withError: ExitCode(failure.status))
        } catch {
            exit(withError: error)
        }
    }
    
    // MARK: - Private
}
