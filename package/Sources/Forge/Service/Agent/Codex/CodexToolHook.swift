//
//  CodexToolHook.swift
//  Forge
//
//  Created by JSilver on 12/24/26.
//

import Foundation

/// What answers the hooks of one codex process: it tells the turn's observer
/// of each call and writes the answer the way codex reads a hook's output. No
/// hook tells how a command exited, and not every call has an end hook, so the
/// rest of a call is read from its thread's rollout.
actor CodexToolHook {
    /// A call a start hook told of.
    struct Call {
        // MARK: - Property
        let use: ToolUse
        /// The rollout of the thread that made the call.
        let rollout: String
        let startedAt = Date()
        /// When a hook ended the call.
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
    /// What failed the turn: a handler, or an answer codex does not take.
    private(set) var failure: (any Error)?
    
    private let toolCalls: any ToolCallObserving
    private let terminator: SubprocessTerminator
    private let onEvent: AgentInvocation.EventHandler?
    private var calls: [Call] = []
    private var rollouts: [String: CodexRolloutReader] = [:]
    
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
    /// Codex blocks a tool on exit 2, so a payload that names no call exits with it.
    func answer(_ payload: JSONValue) async -> BackendHookReply {
        guard
            let event = payload["hook_event_name"]?.stringValue,
            let id = payload["tool_use_id"]?.stringValue,
            let name = payload["tool_name"]?.stringValue
        else {
            return BackendHookReply(output: "forge: the hook's input names no tool call", exitCode: 2)
        }
        
        switch event {
        case "PreToolUse":
            return await start(
                CodexTranslator.toolUse(
                    id: id,
                    name: name,
                    input: payload["tool_input"] ?? .null,
                    isSubagents: payload["agent_id"]?.stringValue != nil
                ),
                rollout: payload["transcript_path"]?.stringValue ?? ""
            )
        
        case "PostToolUse":
            return await end(id, response: payload["tool_response"] ?? .null)
        
        default:
            return BackendHookReply(output: "forge: no hook of Forge's runs at \(event)", exitCode: 2)
        }
    }
    
    /// The process is over. The calls still open end as their rollouts have
    /// it, and as failed ones where those hold no end. The answer is the calls
    /// of the turn: the ones the hooks told of, and those of `streamed`, the
    /// process's own stream, that have no hook.
    func finish(_ streamed: [ToolEvent]) async -> [ToolEvent] {
        await toolCalls.processDidEnd()
        
        for rollout in rollouts.keys { rollouts[rollout]?.read() }
        
        for index in calls.indices where calls[index].outcome == nil {
            let record = record(of: calls[index])
            let outcome = record?.outcome
                ?? ToolOutcome(status: .failed, output: record?.answer ?? "codex has no record of the call's end")
            
            calls[index].outcome = outcome
            onEvent?(.toolEnded(calls[index].use, outcome))
            
            do {
                try await toolCalls.toolDidEnd(id: calls[index].use.id, outcome: outcome)
            } catch {
                fail(error)
            }
        }
        
        return calls.map(\.event) + streamed.filter { event in !CodexTranslator.hasHook(event) }
    }
    
    // MARK: - Private
    private static func denial(_ reason: String, context: String? = nil) -> BackendHookReply {
        var output: [String: JSONValue] = [
            "hookEventName": "PreToolUse",
            "permissionDecision": "deny",
            "permissionDecisionReason": .string(reason)
        ]
        
        if let context { output["additionalContext"] = .string(context) }
        
        return BackendHookReply(json: ["hookSpecificOutput": .object(output)])
    }
    
    private static func message(of error: any Error) -> String {
        (error as? any ForgeError)?.message ?? String(describing: error)
    }
    
    private func start(_ use: ToolUse, rollout: String) async -> BackendHookReply {
        // A turn that failed starts no more tools.
        if let failure { return Self.denial(Self.message(of: failure)) }
        
        if rollouts[rollout] == nil { rollouts[rollout] = CodexRolloutReader(file: URL(fileURLWithPath: rollout)) }
        
        let index = calls.count
        
        calls.append(Call(use: use, rollout: rollout))
        onEvent?(.toolStarted(use))
        
        do {
            switch try await toolCalls.toolWillStart(use) {
            case nil:
                return failure.map { failure in Self.denial(Self.message(of: failure)) } ?? BackendHookReply()
            
            case let .deny(reason):
                close(index, ToolOutcome(status: .denied, output: reason))
                
                return Self.denial(reason, context: await toolCalls.takeContext(endedBy: use, limit: nil))
            
            case .allow:
                let refusal = BackendHookUnsupported(
                    "tool_start allowed a call of \(use.name), and a hook of codex has no answer that allows one:"
                        + " return null to leave the call to the permission"
                )
                
                fail(refusal)
                
                await end(index, ToolOutcome(status: .failed, output: refusal.message))
                
                return Self.denial(refusal.message)
            }
        } catch {
            fail(error)
            close(index, ToolOutcome(status: .failed, output: Self.message(of: error)))
            
            return Self.denial(Self.message(of: error))
        }
    }
    
    /// Of the calls that failed codex runs an end hook for a command alone,
    /// whose end the rollout already has.
    private func end(_ id: String, response: JSONValue) async -> BackendHookReply {
        guard let index = calls.firstIndex(where: { call in call.use.id == id && call.outcome == nil }) else {
            return BackendHookReply()
        }
        
        rollouts[calls[index].rollout]?.read()
        
        await end(
            index,
            ToolOutcome(
                status: record(of: calls[index])?.outcome?.status ?? .succeeded,
                output: response.stringValue ?? (try? response.text()) ?? ""
            )
        )
        
        guard failure == nil, let context = await toolCalls.takeContext(endedBy: calls[index].use, limit: nil) else {
            return BackendHookReply()
        }
        
        return BackendHookReply(
            json: ["hookSpecificOutput": ["hookEventName": "PostToolUse", "additionalContext": .string(context)]]
        )
    }
    
    private func end(_ index: Int, _ outcome: ToolOutcome) async {
        close(index, outcome)
        
        do {
            try await toolCalls.toolDidEnd(calls[index].use, outcome: outcome)
        } catch {
            fail(error)
        }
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
    
    private func record(of call: Call) -> CodexCallRecord? {
        rollouts[call.rollout]?.records[call.use.id]
    }
}
