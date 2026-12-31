//
//  OpenAICompatibleTranslator.swift
//  Forge
//
//  Created by JSilver on 8/9/26.
//

import Foundation

struct OpenAICompatibleTranslator: AgentTranslator {
    // MARK: - Property
    private static let commandTool = ToolSpec(
        name: "run_command",
        description: "Run one executable directly. The argv must match a command the agent is let run.",
        parametersJSON: #"{"type":"object","properties":{"argv":{"type":"array","items":{"type":"string"},"minItems":1,"description":"Executable followed by its arguments"}},"required":["argv"]}"#
    )
    
    private let permissions: PermissionTable<CommandAuthorizationPolicy>
    
    // MARK: - Initializer
    init(permissions: PermissionTable<CommandAuthorizationPolicy> = PermissionTable(for: .openAICompatible)) {
        self.permissions = permissions
    }
    
    // MARK: - Public
    func translate(_ agent: Agent) throws -> OpenAICompatibleAgentConfiguration {
        // Forge runs the commands here, and runs none for an agent without a permission.
        let commandAuthorization = try permissions.meaning(for: agent) ?? CommandAuthorizationPolicy(allowed: [])
        
        return OpenAICompatibleAgentConfiguration(
            model: agent.model?.specifiedModel,
            effort: agent.effort,
            workingDirectory: agent.workingDirectory,
            environment: agent.environment.isEmpty ? nil : agent.environment,
            commandAuthorization: commandAuthorization,
            tools: commandAuthorization.isEmpty ? [] : [Self.commandTool]
        )
    }
    
    // MARK: - Private
}
