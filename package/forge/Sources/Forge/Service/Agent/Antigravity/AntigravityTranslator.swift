//
//  AntigravityTranslator.swift
//  Forge
//
//  Created by JSilver on 12/31/26.
//

import Foundation

struct AntigravityTranslator: AgentTranslator {
    // MARK: - Property
    private static let commandToolName = "run_command"
    
    private let permissions: PermissionTable<[String]>
    
    // MARK: - Initializer
    init(permissions: PermissionTable<[String]> = PermissionTable(for: .antigravity)) {
        self.permissions = permissions
    }
    
    // MARK: - Public
    /// One call of one of agy's tools, as its stream and its hooks tell of it.
    static func toolUse(id: String, name: String, input: JSONValue, isSubagents: Bool = false) -> ToolUse {
        ToolUse(
            id: id,
            name: name,
            input: input,
            command: name == commandToolName ? input["CommandLine"]?.stringValue : nil,
            isSubagents: isSubagents
        )
    }
    
    /// The end of a call, as its stream and its hooks tell of it. A command
    /// that ran is no error to agy, whatever it exited with, and the output of
    /// one that took long begins with how long.
    static func outcome(of name: String, output: String, error: String?) -> ToolOutcome {
        if let error, !error.isEmpty { return ToolOutcome(status: .failed, output: error) }
        
        guard
            name == commandToolName,
            let exit = output.prefixMatch(of: /(?:Duration: [^\n]*\n)?Command exited with code (-?\d+)\./),
            exit.1 != "0"
        else {
            return ToolOutcome(output: output)
        }
        
        return ToolOutcome(status: .failed, output: output)
    }
    
    func translate(_ agent: Agent) throws -> AntigravityAgentConfiguration {
        AntigravityAgentConfiguration(
            model: agent.model?.specifiedModel,
            effort: agent.effort,
            workingDirectory: agent.workingDirectory,
            environment: agent.environment,
            permissionArguments: try permissions.meaning(for: agent) ?? []
        )
    }
    
    // MARK: - Private
}
