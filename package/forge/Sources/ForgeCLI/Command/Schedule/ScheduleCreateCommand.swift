//
//  ScheduleCreateCommand.swift
//  ForgeCLI
//
//  Created by JSilver on 8/9/26.
//

import ArgumentParser
import Foundation
import Forge

struct ScheduleCreateCommand: ParsableCommand {
    // MARK: - Property
    static let configuration = CommandConfiguration(
        commandName: "create",
        abstract: "Create a schedule.",
        discussion: """
            Registers a schedule in state_directory/schedule.
            Fires either a workflow at a path (`--workflow <path>`) or an
            inline workflow (`--spec <json>`) on a trigger, exactly one of:

                --every <dur>            repeat forever, every interval
                --at <HH:mm> --timezone  repeat on a wall-clock (combine --days)
                --once <ts> --timezone   fire once at 'yyyy-MM-dd HH:mm:ss'
                --after <dur>            fire once, this much from now

            `--once`/`--after` are one-shot fires, removed by the daemon once
            fired. The target flags are mutually exclusive;
            inline `spec` runs gated by the `<inline>` sigil, the same shape
            as `workflow dispatch --spec`.

            Creation is policy-gated: whoever creates it must be allowed to
            dispatch the target workflow directly (policy/*.yaml), or the
            registration is refused. Each fire is asked again, as
            system:schedule:<id>, unless an admin created it. You are one
            without a token.

            Remove with `forge schedule delete <id>`.

            Example values (`<path>`, channel IDs, JSON contents) are
            placeholders; substitute your own.

            EXAMPLE: a workflow at a path, repeating:
                forge schedule create --workflow <path> \\
                    --every 1h --inputs '{"channel":"<channel-id>"}'

            EXAMPLE: inline spec, one-shot in 30 minutes:
                forge schedule create --after 30m --spec '{
                  "failing": ["nonzero_exit", "timeout"],
                  "body": [{"value": {"call": {"procedure": "shell", "arguments": {"command": [
                    "forge", "service", "send", "slack", "--payload",
                    "{\\"kind\\":\\"slack.thread\\",\\"target\\":\\"<permalink>\\",\\"text\\":\\"<message>\\"}"
                  ]}}}}]
                }'
            """
    )
    
    @OptionGroup var global: GlobalOptions
    
    @Option(help: "The workflow's path, absolute or under the working directory. Omit when using --spec.")
    var workflow: String?
    
    @Option(help: "Inline workflow JSON, one procedure; use instead of --workflow.")
    var spec: String?
    
    @OptionGroup var fields: ScheduleFieldOptions
    
    @Option(help: "Schedule id (default: auto-generated).")
    var id: String?
    
    @Flag(help: "Emit JSON.")
    var json: Bool = false
    
    // MARK: - Initializer
    // MARK: - Public
    func run() throws {
        let client = Client(global, context: "schedule create")
        
        var params = fields.params
        
        if let workflow { params["workflow"] = .string(workflow) }
        if let spec { params["spec"] = JSONValue(objectArgument: spec, flag: "--spec") }
        if let id { params["id"] = .string(id) }
        
        client.call("schedule.create", params).printResult(json: json)
    }
    
    // MARK: - Private
}
