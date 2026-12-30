//
//  ScheduleUpdateCommand.swift
//  ForgeCLI
//
//  Created by JSilver on 12/31/26.
//

import ArgumentParser
import Foundation
import Forge

struct ScheduleUpdateCommand: ParsableCommand {
    // MARK: - Property
    static let configuration = CommandConfiguration(
        commandName: "update",
        abstract: "Change a schedule.",
        discussion: """
            Changes when a schedule fires, its inputs or its concurrency, and
            leaves what you do not give as it was, disabled as well. A trigger
            is given whole, as `create` takes it, and so is `--inputs`. With
            another trigger the schedule counts from now.

            One that an admin made and anybody else changes, such as a
            workflow, is theirs from then on, and each fire asks the policy.

            What it starts stays: make another schedule for another workflow.
            One that is written in config.toml is changed there.

            EXAMPLE:
                forge schedule update tidy --every 2h
            """
    )
    
    @OptionGroup var global: GlobalOptions
    
    @Argument(help: "Schedule id.")
    var id: String
    
    @OptionGroup var fields: ScheduleFieldOptions
    
    @Flag(help: "Emit JSON.")
    var json: Bool = false
    
    // MARK: - Initializer
    // MARK: - Public
    func run() throws {
        let client = Client(global, context: "schedule update")
        
        client.call("schedule.update", fields.params.merging(["id": .string(id)]) { _, id in id })
            .printResult(json: json)
    }
    
    // MARK: - Private
}
