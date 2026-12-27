//
//  JobCommand.swift
//  JobCLI
//
//  Created by JSilver on 12/28/26.
//

import ArgumentParser
import ForgeService

@main
struct JobCommand: ParsableCommand {
    // MARK: - Property
    static let configuration = CommandConfiguration(
        commandName: "forge-job",
        abstract: "Keeps tickets of work that outlives the sessions that do it.",
        discussion: """
            A job is the record of one piece of work: what is to be done (`title`,
            `brief`, `refs`), how far it has come (`status`, `plan`) and who did
            what (`comments`, `runs`). Whoever picks it up next goes on from that
            alone.
            
            A `status`, of a ticket and of an item of its plan alike, is one of
            todo, doing, blocked, done and dropped.
            
            Every change is stamped with the principal that made it and the run it
            was made from. A run that updates a ticket takes it up: `runs` tells
            when, and how the run ended.
            
            `serve` is the service, which a forge daemon runs. The others speak to
            it through `forge service send`, with the instance and the token the
            environment gives forge (FORGE_INSTANCE, FORGE_ACCESS_TOKEN).
            They run the `forge` that FORGE_BIN names, or the one on PATH, and
            exit with its status where the call fails.
            """,
        version: packageVersion,
        subcommands: [
            ServeCommand.self,
            CreateCommand.self,
            ShowCommand.self,
            ListCommand.self,
            UpdateCommand.self,
            DeleteCommand.self
        ]
    )
    
    // MARK: - Initializer
    // MARK: - Lifecycle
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
    
    // MARK: - Public
    // MARK: - Private
}
