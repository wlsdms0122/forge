//
//  ProviderCommand.swift
//  ForgeCLI
//
//  Created by JSilver on 12/31/26.
//

import ArgumentParser
import Foundation

struct ProviderCommand: ParsableCommand {
    // MARK: - Property
    static let configuration = CommandConfiguration(
        commandName: "provider",
        abstract: "Inspect the status of configured agent providers.",
        discussion: """
            Reports what each configured `[provider.<name>]` can say about its
            installation, login, and remaining quota. Forge only reads and
            reports these states; it does not choose between providers or manage
            accounts.
            """,
        subcommands: [
            ProviderStatusCommand.self
        ]
    )
    
    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}
