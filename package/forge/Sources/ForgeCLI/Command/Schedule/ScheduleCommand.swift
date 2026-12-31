//
//  ScheduleCommand.swift
//  ForgeCLI
//
//  Created by JSilver on 8/8/26.
//

import ArgumentParser
import Foundation

struct ScheduleCommand: ParsableCommand {
    // MARK: - Property
    static let configuration = CommandConfiguration(
        commandName: "schedule",
        abstract: "Inspect, create, change, and toggle workflow schedules.",
        discussion: """
            Schedules fire a workflow on a trigger. Repeating: `--every`
            interval or `--at` wall-clock, forever. One-shot: `--once`
            wall-clock or `--after` relative delay, fired exactly once. A
            single surface covers both repeating and one-shot.

            A schedule you make with `create` is daemon state, one file each
            under state_directory/schedule/. `update` changes it, and `delete`
            removes it. A repeating one stands until it is deleted; a one-shot
            is removed once it has fired. After changing such a file by hand,
            run `forge reload` before anything else: the next command that
            changes the schedule overwrites the file.

            One you want for good is written in config.toml instead, and is
            there for as long as it is written:

                [schedule.morning]
                workflow = "greet.yaml"
                at = "09:00"
                timezone = "Asia/Seoul"
                inputs = { who = "Monday" }

            `forge reload` puts it in force. It repeats (`every`, or `at` with
            `days`), and `disable` pauses it across restarts. A package brings
            its own, listed as <package>:<name>.
            """,
        subcommands: [
            ScheduleListCommand.self,
            ScheduleCreateCommand.self,
            ScheduleUpdateCommand.self,
            ScheduleDeleteCommand.self,
            ScheduleEnableCommand.self,
            ScheduleDisableCommand.self,
        ]
    )
    
    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}
