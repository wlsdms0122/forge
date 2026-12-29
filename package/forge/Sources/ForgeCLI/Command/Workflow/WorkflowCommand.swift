//
//  WorkflowCommand.swift
//  ForgeCLI
//
//  Created by JSilver on 8/8/26.
//

import ArgumentParser
import Forge
import Foundation

struct WorkflowCommand: ParsableCommand {
    // MARK: - Property
    static let configuration = CommandConfiguration(
        commandName: "workflow",
        abstract: "Dispatch and inspect workflow runs.",
        subcommands: [
            WorkflowDispatchCommand.self,
            WorkflowDescribeCommand.self,
            WorkflowActiveCommand.self,
            WorkflowWatchCommand.self,
            WorkflowHealthCommand.self,
            WorkflowCancelCommand.self,
            WorkflowCheckCommand.self
        ]
    )
    
    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}
