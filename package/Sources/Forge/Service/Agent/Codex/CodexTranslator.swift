//
//  CodexTranslator.swift
//  Forge
//
//  Created by JSilver on 8/8/26.
//

import Foundation

struct CodexTranslator: AgentTranslator {
    // MARK: - Property
    /// The tools no argument below turns off, besides the shell. A shell reads
    /// and writes files too, so the two go with it.
    private static let alwaysOn: [AgentTool] = [.filesRead, .filesWrite, .modelContextProtocol("*")]
    
    // MARK: - Initializer
    init() {
    }
    
    // MARK: - Public
    func translate(_ agent: Agent) throws -> AgentTranslation<CodexAgentConfiguration> {
        var diagnostics: [AgentTranslationDiagnostic] = []
        
        if let allowed = agent.allowed {
            try Self.validate(allowed, permissionMode: agent.permissionMode)
            
            for tool in Self.alwaysOn where !allowed.contains(tool) {
                diagnostics.append(
                    AgentTranslationDiagnostic(
                        field: "tools.allowed",
                        message: "\(tool) is not in the list, and codex exec cannot hide it; it was"
                            + " left available"
                    )
                )
            }
        }
        
        if agent.allowed?.contains(.schedule) == true {
            diagnostics.append(
                AgentTranslationDiagnostic(
                    field: "tools.allowed",
                    message: "codex exec has no tool under schedule; it was left unavailable"
                )
            )
        }
        
        let allowedTools: [AgentTool]? = agent.permissionMode == .restrict ? [] : agent.allowed
        
        var permissionArguments: [String] = []
        
        switch agent.permissionMode {
        case nil:
            break
        
        case .safe:
            permissionArguments += ["-c", "sandbox_mode=\"workspace-write\""]
            permissionArguments += ["-c", "approval_policy=\"never\""]
        
        case .restrict:
            permissionArguments += ["-c", "sandbox_mode=\"read-only\""]
            permissionArguments += ["-c", "approval_policy=\"never\""]
            
            diagnostics.append(
                AgentTranslationDiagnostic(
                    field: "permission",
                    message: "codex exec has no interactive approver in Forge; restrict was"
                        + " lowered to a read-only sandbox, where the shell still runs, with web"
                        + " search and subagents off"
                )
            )
        
        case .bypass:
            permissionArguments.append("--dangerously-bypass-approvals-and-sandbox")
        }
        
        var configurationArguments: [String] = []
        
        if let allowedTools, !allowedTools.contains(.web) {
            configurationArguments += ["-c", "web_search=\"disabled\""]
        }
        
        if let allowedTools, !allowedTools.contains(.delegate) {
            // A feature turned on for its second version goes before `agents.enabled`.
            configurationArguments += ["-c", "agents.enabled=false"]
            configurationArguments += ["-c", "features.multi_agent_v2=false"]
        }
        
        let environmentNames = Set(
            ["PATH", "HOME", "TMPDIR", "LANG", "TERM", "FORGE_*"] + agent.environment.keys
        )
        let environmentList = environmentNames
            .sorted()
            .map(Self.tomlString)
            .joined(separator: ",")
        
        configurationArguments += ["-c", "shell_environment_policy.inherit=\"all\""]
        configurationArguments += [
            "-c", "shell_environment_policy.ignore_default_excludes=true"
        ]
        configurationArguments += [
            "-c",
            "shell_environment_policy.include_only=[\(environmentList)]"
        ]
        
        let model = agent.model?.specifiedModel
        
        return AgentTranslation(
            CodexAgentConfiguration(
                model: model,
                workingDirectory: agent.workingDirectory,
                environment: agent.environment,
                permissionArguments: permissionArguments,
                configurationArguments: configurationArguments
            ),
            diagnostics: diagnostics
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
    /// Refuses a list codex would run past. Under `bypass` that is one without a
    /// command, since the shell is always on; a pattern there narrows nothing.
    /// Elsewhere it is any that leaves out a tool that is always on, or holds
    /// one to a pattern, and no command pattern stands for every command.
    private static func validate(_ allowed: [AgentTool], permissionMode: PermissionMode?) throws {
        let isBypass = permissionMode == .bypass
        let required = [ToolKind.command] + (isBypass ? [] : alwaysOn.map(\.kind))
        let hidden = required.filter { kind in !allowed.contains { tool in tool.kind == kind } }
        let showsEveryServer = allowed.contains(.modelContextProtocol("*"))
        let narrowed = isBypass ? [] : allowed.filter { tool in
            switch tool {
            case .command:
                return true
            
            case .modelContextProtocol:
                return !showsEveryServer
            
            case .filesRead, .filesWrite, .web, .delegate, .schedule:
                return false
            }
        }
        
        var reasons: [String] = []
        
        if !hidden.isEmpty {
            reasons.append("it cannot hide \(hidden.map(\.rawValue).joined(separator: ", "))")
        }
        
        if !narrowed.isEmpty {
            reasons.append("it cannot narrow \(narrowed.map(\.description).joined(separator: ", "))")
        }
        
        guard reasons.isEmpty else {
            throw AgentValidationError(
                "codex cannot hold its tools to this 'allowed': \(reasons.joined(separator: ", and "))."
                    + " Leave 'allowed' out and bound the run with 'permission_mode': 'restrict' for a"
                    + " read-only sandbox, 'safe' for one that writes in the working directory"
            )
        }
    }
    
    private static func tomlString(_ value: String) -> String {
        "\"" + value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
}
