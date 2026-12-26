//
//  ClaudeToolHook.swift
//  Forge
//
//  Created by JSilver on 12/1/26.
//

import Foundation

/// The hooks Forge hands a claude process around its tools: the settings that
/// have claude run them, and what answers one, which tells the turn's observer
/// of the call and writes its answer the way claude reads a hook's output.
struct ClaudeToolHook: Sendable {
    // MARK: - Property
    // The wait for a step slot counts against a hook, so the limit is a day
    // where claude's own is ten minutes.
    private static let timeoutSeconds = 86_400
    // claude puts a longer text of a hook in a file its agent may not read, and
    // shows the start of it. It counts in UTF-16 units.
    private static let contextLimit = 10_000
    private static let events = ["PreToolUse", "PostToolUse", "PostToolUseFailure"]
    
    let toolCalls: any ToolCallObserving
    
    // MARK: - Initializer
    // MARK: - Public
    /// The settings that have claude run `command` at every tool's start and end.
    static func settings(command: String) throws -> String {
        let hook: JSONValue = [
            "matcher": "*",
            "hooks": [["type": "command", "command": .string(command), "timeout": .int(timeoutSeconds)]]
        ]
        
        return try JSONValue.object(
            ["hooks": .object(Dictionary(uniqueKeysWithValues: events.map { event in (event, [hook]) }))]
        ).text()
    }
    
    /// claude blocks a tool only on exit 2, so a payload that names no call
    /// exits with it.
    func answer(_ payload: JSONValue) async -> BackendHookReply {
        guard
            let event = payload["hook_event_name"]?.stringValue,
            let id = payload["tool_use_id"]?.stringValue,
            let name = payload["tool_name"]?.stringValue
        else {
            return BackendHookReply(output: "forge: the hook's input names no tool call", exitCode: 2)
        }
        
        // An agent of the turn started with a type of its own is told of by
        // `agent_type` too, and only a subagent has an id.
        let use = ClaudeTranslator.toolUse(
            id: id,
            name: name,
            input: payload["tool_input"] ?? .null,
            isSubagents: payload["agent_id"]?.stringValue != nil
        )
        
        switch event {
        case "PreToolUse":
            return await start(use)
        
        case "PostToolUse":
            return await end(
                use,
                outcome: ToolOutcome(output: Self.output(payload["tool_response"] ?? .null)),
                at: event
            )
        
        case "PostToolUseFailure":
            return await end(
                use,
                outcome: ToolOutcome(status: .failed, output: payload["error"]?.stringValue ?? ""),
                at: event
            )
        
        default:
            return BackendHookReply(output: "forge: no hook of Forge's runs at \(event)", exitCode: 2)
        }
    }
    
    // MARK: - Private
    private func start(_ use: ToolUse) async -> BackendHookReply {
        do {
            switch try await toolCalls.toolWillStart(use) {
            case nil:
                return BackendHookReply()
            
            case .allow:
                return BackendHookReply(json: ["hookSpecificOutput": Self.decision("allow", reason: nil)])
            
            case let .deny(reason):
                return BackendHookReply(
                    json: [
                        "hookSpecificOutput": Self.decision(
                            "deny",
                            reason: reason,
                            context: await toolCalls.takeContext(endedBy: use, limit: Self.contextLimit)
                        )
                    ]
                )
            }
        } catch {
            let message = Self.message(of: error)
            
            // The denial keeps the tool from running, and the stop ends the turn.
            return BackendHookReply(
                json: [
                    "continue": false,
                    "stopReason": .string(message),
                    "hookSpecificOutput": Self.decision("deny", reason: message)
                ]
            )
        }
    }
    
    private func end(_ use: ToolUse, outcome: ToolOutcome, at event: String) async -> BackendHookReply {
        do {
            try await toolCalls.toolDidEnd(use, outcome: outcome)
            
            guard let context = await toolCalls.takeContext(endedBy: use, limit: Self.contextLimit) else {
                return BackendHookReply()
            }
            
            return BackendHookReply(
                json: ["hookSpecificOutput": ["hookEventName": .string(event), "additionalContext": .string(context)]]
            )
        } catch {
            return BackendHookReply(json: ["continue": false, "stopReason": .string(Self.message(of: error))])
        }
    }
    
    private static func decision(_ decision: String, reason: String?, context: String? = nil) -> JSONValue {
        var output: [String: JSONValue] = [
            "hookEventName": "PreToolUse",
            "permissionDecision": .string(decision)
        ]
        
        if let reason { output["permissionDecisionReason"] = .string(reason) }
        if let context { output["additionalContext"] = .string(context) }
        
        return .object(output)
    }
    
    /// What a tool returned: its text, or the JSON claude holds it as.
    private static func output(_ response: JSONValue) -> String {
        if case let .string(text) = response { return text }
        
        return (try? response.text()) ?? ""
    }
    
    private static func message(of error: any Error) -> String {
        (error as? any ForgeError)?.message ?? String(describing: error)
    }
}
