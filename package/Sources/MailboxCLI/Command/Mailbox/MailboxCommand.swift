//
//  MailboxCommand.swift
//  MailboxCLI
//
//  Created by JSilver on 12/26/26.
//

import ArgumentParser
import ForgeService

@main
struct MailboxCommand: ParsableCommand {
    // MARK: - Property
    static let configuration = CommandConfiguration(
        commandName: "forge-mailbox",
        abstract: "Holds letters under the name they are for, until someone takes them.",
        discussion: """
            `serve` is the service, which a forge daemon runs. The others speak to
            it through `forge service send`, with the instance and the token the
            environment gives forge (FORGE_INSTANCE, FORGE_ACCESS_TOKEN).

            They run the `forge` that FORGE_BIN names, or the one on PATH, and
            exit with its status where the call fails.
            """,
        version: packageVersion,
        subcommands: [
            ServeCommand.self,
            ListCommand.self,
            TakeCommand.self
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
