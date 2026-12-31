//
//  CodexTranslator.swift
//  Forge
//
//  Created by JSilver on 8/8/26.
//

import Foundation

struct CodexTranslator: AgentTranslator {
    // MARK: - Property
    /// The hooks' name for a command line.
    private static let commandToolName = "Bash"
    /// The tools codex runs no hook for, by the names its stream gives them.
    private static let hooklessToolNames: Set<String> = ["exec", "wait", "write_stdin", "tool_search"]
    private static let searchToolName = "WebSearch"
    
    private let permissions: PermissionTable<[String]>
    
    // MARK: - Initializer
    init(permissions: PermissionTable<[String]> = PermissionTable(for: .codex)) {
        self.permissions = permissions
    }
    
    // MARK: - Public
    /// One call of one of codex's tools, as its hooks tell of it.
    static func toolUse(id: String, name: String, input: JSONValue, isSubagents: Bool = false) -> ToolUse {
        ToolUse(
            id: id,
            name: name,
            input: input,
            command: name == commandToolName ? input["command"]?.stringValue : nil,
            isSubagents: isSubagents
        )
    }
    
    /// Whether codex runs its hooks for the call an event of its stream tells
    /// of. The tools without one are told by their name alone, but for a
    /// search: a `wait` with an input is the one on a subagent.
    static func hasHook(_ event: ToolEvent) -> Bool {
        guard let name = event.name else { return false }
        
        return event.input == nil ? !hooklessToolNames.contains(name) : name != searchToolName
    }
    
    static func tomlString(_ value: String) -> String {
        "\"" + value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
    
    func translate(_ agent: Agent) throws -> CodexAgentConfiguration {
        let environmentNames = Set(
            ["PATH", "HOME", "TMPDIR", "LANG", "TERM", "FORGE_*"] + agent.environment.keys
        )
        let environmentList = environmentNames
            .sorted()
            .map(Self.tomlString)
            .joined(separator: ",")
        
        return CodexAgentConfiguration(
            model: agent.model?.specifiedModel,
            effort: agent.effort,
            workingDirectory: agent.workingDirectory,
            environment: agent.environment,
            permissionArguments: try permissions.meaning(for: agent) ?? [],
            configurationArguments: [
                "-c", "shell_environment_policy.inherit=\"all\"",
                "-c", "shell_environment_policy.ignore_default_excludes=true",
                "-c", "shell_environment_policy.include_only=[\(environmentList)]"
            ]
        )
    }
    
    func agentArguments(configuration: CodexAgentConfiguration, effort: String? = nil) -> [String] {
        var arguments: [String] = []
        
        if let model = configuration.model { arguments += ["--model", model] }
        if let effort = effort ?? configuration.effort {
            arguments += ["-c", "model_reasoning_effort=\(Self.tomlString(effort))"]
        }
        
        arguments += configuration.permissionArguments
        arguments += configuration.configurationArguments
        
        return arguments
    }
    
    // MARK: - Private
}
