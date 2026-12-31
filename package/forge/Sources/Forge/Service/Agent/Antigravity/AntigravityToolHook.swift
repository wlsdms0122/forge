//
//  AntigravityToolHook.swift
//  Forge
//
//  Created by JSilver on 12/31/26.
//

import Foundation

/// The hooks Forge hands an agy process around its tools: the declaration that
/// has agy run them, and what answers one, which tells the turn's observer of
/// the call and writes the answer the way agy reads a hook's output. A call
/// goes by its step, which is all that agy's stream and its hooks both name.
actor AntigravityToolHook {
    /// A call a start hook told of.
    struct Call {
        // MARK: - Property
        let use: ToolUse
        let conversation: String
        let startedAt = Date()
        var completedAt: Date?
        var outcome: ToolOutcome?
        
        var event: ToolEvent {
            var event = ToolEvent(
                id: use.id,
                name: use.name,
                input: try? use.input.text(),
                result: outcome?.output ?? "",
                isError: outcome?.status != .succeeded,
                startedAt: startedAt,
                completedAt: completedAt,
                command: use.command
            )
            event.isSubagents = use.isSubagents
            
            return event
        }
        
        // MARK: - Initializer
        // MARK: - Public
        // MARK: - Private
    }
    
    // MARK: - Property
    static let events = ["PreToolUse", "PostToolUse", "PreInvocation"]
    
    // The wait for a step slot counts against a hook, so the limit is a day.
    private static let timeoutSeconds = 86_400
    private static let textSeparator = "\n\n"
    
    /// What failed the turn: the first handler that failed.
    private(set) var failure: (any Error)?
    
    private let toolCalls: any ToolCallObserving
    private let terminator: SubprocessTerminator
    private let onEvent: AgentInvocation.EventHandler?
    private var calls: [Call] = []
    /// The calls whose handlers ran since the agent of each conversation last
    /// asked the model, in the order they were over.
    private var handled: [String: [ToolUse]] = [:]
    
    // MARK: - Initializer
    init(
        toolCalls: any ToolCallObserving,
        terminator: SubprocessTerminator,
        onEvent: AgentInvocation.EventHandler? = nil
    ) {
        self.toolCalls = toolCalls
        self.terminator = terminator
        self.onEvent = onEvent
    }
    
    // MARK: - Public
    /// The `hooks.json` that has agy run `command` around every tool and ahead
    /// of every request of the model.
    static func declaration(running command: String) -> JSONValue {
        let handlers = events.map { event -> (String, JSONValue) in
            let handler: JSONValue = [
                "type": "command",
                "command": .string(line(running: command, at: event)),
                "timeout": .int(timeoutSeconds)
            ]
            
            return (event, event == "PreInvocation" ? [handler] : [["matcher": "*", "hooks": [handler]]])
        }
        
        return ["forge": .object(Dictionary(uniqueKeysWithValues: handlers))]
    }
    
    /// The line agy runs at an event. It goes on as if a hook that failed had
    /// said nothing, so the line answers for one that did: the tool does not
    /// run, and the model is not asked.
    static func line(running command: String, at event: String) -> String {
        let reason = "forge: the hook did not answer"
        let answer = switch event {
        case "PreToolUse": denial(reason)
        case "PreInvocation": termination(reason)
        default: BackendHookReply(json: [:])
        }
        
        return "answer=$(\(command)) && printf '%s' \"$answer\" || printf '%s' '\(answer.output)'"
    }
    
    func answer(_ payload: JSONValue) async -> BackendHookReply {
        guard
            let event = payload["hookEventName"]?.stringValue,
            let conversation = payload["conversationId"]?.stringValue
        else {
            return BackendHookReply(output: "forge: the hook's input names no event of a conversation", exitCode: 2)
        }
        
        if event == "PreInvocation" { return await proceed(conversation) }
        
        guard
            let step = payload["stepIdx"]?.intValue,
            let name = payload["toolCall"]?["name"]?.stringValue
        else {
            return BackendHookReply(output: "forge: the hook's input names no tool call", exitCode: 2)
        }
        
        let isSubagents = conversation != payload["rootConversationId"]?.stringValue ?? conversation
        let id = isSubagents ? "\(conversation)/\(step)" : String(step)
        
        switch event {
        case "PreToolUse":
            return await start(
                AntigravityTranslator.toolUse(
                    id: id,
                    name: name,
                    input: payload["toolCall"]?["args"] ?? .null,
                    isSubagents: isSubagents
                ),
                in: conversation
            )
        
        case "PostToolUse":
            await end(
                id,
                outcome: AntigravityTranslator.outcome(
                    of: name,
                    output: payload["result"]?.stringValue ?? "",
                    error: payload["error"]?.stringValue
                )
            )
            
            return BackendHookReply(json: [:])
        
        default:
            return BackendHookReply(output: "forge: no hook of Forge's runs at \(event)", exitCode: 2)
        }
    }
    
    /// The process is over. agy runs no end hook for a call it refused, so the
    /// calls still open end as `streamed`, the process's own stream, has them.
    /// The answer is the calls of the turn, with those of the stream that no
    /// hook told of.
    func finish(_ streamed: [ToolEvent]) async -> [ToolEvent] {
        await toolCalls.processDidEnd()
        
        for index in calls.indices where calls[index].outcome == nil {
            let event = streamed.first { event in event.id == calls[index].use.id }
            let outcome = event.map { event in ToolOutcome(event) }
                ?? ToolOutcome(status: .failed, output: ToolOutcome.unended)
            
            calls[index].outcome = outcome
            calls[index].completedAt = event?.completedAt
            onEvent?(.toolEnded(calls[index].use, outcome))
            
            do {
                try await toolCalls.toolDidEnd(id: calls[index].use.id, outcome: outcome)
            } catch {
                fail(error)
            }
        }
        
        let hooked = Set(calls.map(\.use.id))
        
        return calls.map(\.event) + streamed.filter { event in !hooked.contains(event.id ?? "") }
    }
    
    // MARK: - Private
    private static func denial(_ reason: String) -> BackendHookReply {
        BackendHookReply(json: ["decision": "deny", "reason": .string(reason)])
    }
    
    /// Ends the turn before the model is asked.
    private static func termination(_ reason: String) -> BackendHookReply {
        BackendHookReply(
            json: [
                "injectSteps": [["errorMessage": ["userMessage": .string(reason)]]],
                "terminationBehavior": "terminate"
            ]
        )
    }
    
    private static func message(of error: any Error) -> String {
        (error as? any ForgeError)?.message ?? String(describing: error)
    }
    
    private func start(_ use: ToolUse, in conversation: String) async -> BackendHookReply {
        // A turn that failed starts no more tools.
        if let failure { return Self.denial(Self.message(of: failure)) }
        
        let index = calls.count
        
        calls.append(Call(use: use, conversation: conversation))
        onEvent?(.toolStarted(use))
        
        do {
            let decision = try await toolCalls.toolWillStart(use)
            
            if case let .deny(reason) = decision {
                close(index, ToolOutcome(status: .denied, output: reason))
                handled[conversation, default: []].append(use)
                
                return Self.denial(reason)
            }
            
            // Another call's handler may have failed the turn meanwhile.
            if let failure { return Self.denial(Self.message(of: failure)) }
            
            return BackendHookReply(json: decision == .allow ? ["decision": "auto_approve"] : [:])
        } catch {
            fail(error)
            close(index, ToolOutcome(status: .failed, output: Self.message(of: error)))
            
            return Self.denial(Self.message(of: error))
        }
    }
    
    private func end(_ id: String, outcome: ToolOutcome) async {
        guard let index = calls.firstIndex(where: { call in call.use.id == id && call.outcome == nil }) else { return }
        
        close(index, outcome)
        
        do {
            try await toolCalls.toolDidEnd(calls[index].use, outcome: outcome)
            
            handled[calls[index].conversation, default: []].append(calls[index].use)
        } catch {
            fail(error)
        }
    }
    
    /// The agent of the conversation is about to ask the model, and reads
    /// with it what was returned at the calls it made since it last did.
    private func proceed(_ conversation: String) async -> BackendHookReply {
        if let failure { return Self.termination(Self.message(of: failure)) }
        
        var texts: [String] = []
        
        for use in handled.removeValue(forKey: conversation) ?? [] {
            if let text = await toolCalls.takeContext(endedBy: use, limit: nil) { texts.append(text) }
        }
        
        guard !texts.isEmpty else { return BackendHookReply(json: [:]) }
        
        let text = texts.joined(separator: Self.textSeparator)
        
        return BackendHookReply(json: ["injectSteps": [["systemMessage": ["systemMessage": .string(text)]]]])
    }
    
    private func close(_ index: Int, _ outcome: ToolOutcome) {
        calls[index].outcome = outcome
        calls[index].completedAt = Date()
        onEvent?(.toolEnded(calls[index].use, outcome))
    }
    
    /// The first failure is the turn's, and ends the process.
    private func fail(_ error: any Error) {
        if failure == nil { failure = error }
        
        terminator.terminate()
    }
}
