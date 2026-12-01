//
//  ClaudeTranslator.swift
//  Forge
//
//  Created by JSilver on 8/8/26.
//

import Foundation

struct ClaudeTranslator: AgentTranslator {
    // MARK: - Property
    // claude's tools under each tool of `allowed` that is written without a pattern.
    private static let toolNames: [(kind: ToolKind, names: [String])] = [
        (.filesRead, ["Read", "Glob", "Grep"]),
        (.filesWrite, ["Edit", "Write", "NotebookEdit"]),
        (.web, ["WebFetch", "WebSearch"]),
        (.delegate, ["Agent", "Task", "Workflow"]),
        (.schedule, ["CronCreate", "CronList", "CronDelete", "ScheduleWakeup"])
    ]
    private static let commandToolName = "Bash"
    private static let modelContextProtocolPrefix = "mcp__"
    
    // MARK: - Initializer
    init() {
    }
    
    // MARK: - Public
    static func permissionMode(_ mode: PermissionMode) -> String {
        switch mode {
        case .bypass:
            return "bypassPermissions"
        
        case .safe:
            return "dontAsk"
        
        case .restrict:
            return "default"
        }
    }
    
    static func tools(_ tools: [AgentTool]) -> [String] {
        tools.flatMap { tool in
            nativeNames(tool) { pattern in
                let exactCommand = pattern.fixedTokens.map(shellWord).joined(separator: " ")
                
                guard pattern.acceptsTrailingArguments else { return ["\(commandToolName)(\(exactCommand))"] }
                
                return ["\(commandToolName)(\(exactCommand))", "\(commandToolName)(\(exactCommand) *)"]
            }
        }
    }
    
    static func availableTools(_ tools: [AgentTool]) -> [String] {
        var seen = Set<String>()
        
        return tools
            .flatMap { tool in nativeNames(tool) { _ in [commandToolName] } }
            .filter { name in seen.insert(name).inserted }
    }
    
    // The tool of `allowed` one of claude's tools goes under.
    static func kind(ofToolNamed name: String) -> ToolKind? {
        if name == commandToolName { return .command }
        if name.hasPrefix(modelContextProtocolPrefix) { return .modelContextProtocol }
        
        return toolNames.first { tool in tool.names.contains(name) }?.kind
    }
    
    // One call of one of claude's tools, as the name and the input tell of it.
    static func toolUse(id: String, name: String, input: JSONValue) -> ToolUse {
        let kind = kind(ofToolNamed: name)
        
        return ToolUse(
            id: id,
            kind: kind,
            name: name,
            input: input,
            command: kind == .command ? input["command"]?.stringValue : nil
        )
    }
    
    static func shellWord(_ value: String) -> String {
        let safe = CharacterSet(
            charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_./-=,:@+"
        )
        
        if value.unicodeScalars.allSatisfy({ scalar in safe.contains(scalar) }) { return value }
        
        return "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
    
    func translate(_ agent: Agent) throws -> AgentTranslation<ClaudeAgentConfiguration> {
        let model = agent.model?.specifiedModel
        let allowedTools = agent.allowed
        
        return AgentTranslation(
            ClaudeAgentConfiguration(
                model: model,
                workingDirectory: agent.workingDirectory,
                environment: agent.environment,
                availableTools: allowedTools.map(Self.availableTools),
                allowedTools: allowedTools.map(Self.tools),
                permissionMode: agent.permissionMode.map(Self.permissionMode)
            )
        )
    }
    
    // MARK: - Private
    private static func nativeNames(
        _ tool: AgentTool,
        commandProjection: (CommandPattern) -> [String]
    ) -> [String] {
        switch tool {
        case .modelContextProtocol(let pattern):
            return [modelContextProtocolTool(pattern)]
        
        case .command(let pattern):
            return commandProjection(pattern)
        
        case .filesRead, .filesWrite, .web, .delegate, .schedule:
            return toolNames.first { named in named.kind == tool.kind }?.names ?? []
        }
    }
    
    private static func modelContextProtocolTool(_ pattern: String) -> String {
        if pattern == "*" { return modelContextProtocolPrefix + "*" }
        
        return modelContextProtocolPrefix + pattern.replacingOccurrences(of: ".", with: "__")
    }
}
