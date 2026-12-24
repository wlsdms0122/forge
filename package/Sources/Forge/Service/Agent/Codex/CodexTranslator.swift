//
//  CodexTranslator.swift
//  Forge
//
//  Created by JSilver on 8/8/26.
//

import Foundation

struct CodexTranslator: AgentTranslator {
    // MARK: - Property
    private let permissions: PermissionTable<[String]>
    
    // MARK: - Initializer
    init(permissions: PermissionTable<[String]> = PermissionTable(for: .codexCLI)) {
        self.permissions = permissions
    }
    
    // MARK: - Public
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
    
    func agentArguments(configuration: CodexAgentConfiguration) -> [String] {
        var arguments: [String] = []
        
        if let model = configuration.model { arguments += ["--model", model] }
        
        arguments += configuration.permissionArguments
        arguments += configuration.configurationArguments
        
        return arguments
    }
    
    // MARK: - Private
    private static func tomlString(_ value: String) -> String {
        "\"" + value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
}
