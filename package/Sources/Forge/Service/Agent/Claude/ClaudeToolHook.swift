//
//  ClaudeToolHook.swift
//  Forge
//
//  Created by JSilver on 12/1/26.
//

import Foundation

// The hooks Forge hands a claude process around its tools: the settings that
// have claude run them, and what answers one, which tells the turn's observer
// of the call and writes its answer the way claude reads a hook's output.
struct ClaudeToolHook: Sendable {
    // MARK: - Property
    // The wait for a step slot counts against a hook, so the limit is a day
    // where claude's own is ten minutes.
    private static let timeoutSeconds = 86_400
    private static let events = ["PreToolUse", "PostToolUse", "PostToolUseFailure"]

    let toolCalls: any ToolCallObserving

    // MARK: - Initializer
    // MARK: - Public
    // The settings that have claude run `command` at every tool's start and end.
    static func settings(command: String) throws -> String {
        let hook: JSONValue = [
            "matcher": "*",
            "hooks": [["type": "command", "command": .string(command), "timeout": .int(timeoutSeconds)]]
        ]

        return try text(["hooks": .object(Dictionary(uniqueKeysWithValues: events.map { event in (event, [hook]) }))])
    }

    // claude blocks a tool only on exit 2, so a payload that names no call
    // exits with it.
    func answer(_ payload: JSONValue) async -> BackendHookReply {
        guard
            let event = payload["hook_event_name"]?.stringValue,
            let id = payload["tool_use_id"]?.stringValue,
            let name = payload["tool_name"]?.stringValue
        else {
            return BackendHookReply(output: "forge: the hook's input names no tool call", exitCode: 2)
        }

        let use = ClaudeTranslator.toolUse(id: id, name: name, input: payload["tool_input"] ?? .null)

        switch event {
        case "PreToolUse":
            return await start(use)

        case "PostToolUse":
            return await end(use, outcome: ToolOutcome(output: Self.output(payload["tool_response"] ?? .null)))

        case "PostToolUseFailure":
            return await end(
                use,
                outcome: ToolOutcome(status: .failed, output: payload["error"]?.stringValue ?? "")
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
                return Self.reply(["hookSpecificOutput": Self.decision("allow", reason: nil)])

            case let .deny(reason):
                return Self.reply(["hookSpecificOutput": Self.decision("deny", reason: reason)])
            }
        } catch {
            let message = Self.message(of: error)

            // The denial keeps the tool from running, and the stop ends the turn.
            return Self.reply(
                [
                    "continue": false,
                    "stopReason": .string(message),
                    "hookSpecificOutput": Self.decision("deny", reason: message)
                ]
            )
        }
    }

    private func end(_ use: ToolUse, outcome: ToolOutcome) async -> BackendHookReply {
        do {
            try await toolCalls.toolDidEnd(use, outcome: outcome)

            return BackendHookReply()
        } catch {
            return Self.reply(["continue": false, "stopReason": .string(Self.message(of: error))])
        }
    }

    private static func decision(_ decision: String, reason: String?) -> JSONValue {
        var output: [String: JSONValue] = [
            "hookEventName": "PreToolUse",
            "permissionDecision": .string(decision)
        ]

        if let reason { output["permissionDecisionReason"] = .string(reason) }

        return .object(output)
    }

    private static func reply(_ output: JSONValue) -> BackendHookReply {
        // A reply that cannot be written leaves claude to go on, so it blocks.
        guard let text = try? text(output) else {
            return BackendHookReply(output: "forge: the hook's answer could not be written", exitCode: 2)
        }

        return BackendHookReply(output: text)
    }

    // What a tool returned: its text, or the JSON claude holds it as.
    private static func output(_ response: JSONValue) -> String {
        if case let .string(text) = response { return text }

        return (try? text(response)) ?? ""
    }

    private static func text(_ value: JSONValue) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]

        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }

    private static func message(of error: any Error) -> String {
        (error as? any ForgeError)?.message ?? String(describing: error)
    }
}
