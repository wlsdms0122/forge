//
//  ClaudeTranslator.swift
//  Forge
//
//  Created by JSilver on 8/8/26.
//

import Foundation

struct ClaudeTranslator: AgentTranslator {
    // MARK: - Property
    private static let commandToolName = "Bash"
    /// The tools of claude a subagent runs in.
    private static let subagentToolNames: Set<String> = ["Agent", "Task", "Workflow"]
    
    private let permissions: PermissionTable<[String]>
    
    // MARK: - Initializer
    init(permissions: PermissionTable<[String]> = PermissionTable(for: .claudeCLI)) {
        self.permissions = permissions
    }
    
    // MARK: - Public
    /// One call of one of claude's tools, as the name and the input tell of it.
    static func toolUse(id: String, name: String, input: JSONValue) -> ToolUse {
        ToolUse(
            id: id,
            name: name,
            input: input,
            command: name == commandToolName ? input["command"]?.stringValue : nil,
            runsSubagent: subagentToolNames.contains(name)
        )
    }
    
    static func shellWord(_ value: String) -> String {
        let safe = CharacterSet(
            charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_./-=,:@+"
        )
        
        if value.unicodeScalars.allSatisfy({ scalar in safe.contains(scalar) }) { return value }
        
        return "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
    
    func translate(_ agent: Agent) throws -> ClaudeAgentConfiguration {
        ClaudeAgentConfiguration(
            model: agent.model?.specifiedModel,
            workingDirectory: agent.workingDirectory,
            environment: agent.environment,
            permissionArguments: try permissions.meaning(for: agent) ?? []
        )
    }
    
    // MARK: - Private
}
