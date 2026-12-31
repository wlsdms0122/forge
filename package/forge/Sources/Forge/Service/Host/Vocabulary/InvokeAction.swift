//
//  InvokeAction.swift
//  Forge
//
//  Created by JSilver on 8/9/26.
//

import Foundation
import Warp

/// The agent session envelope. It resolves the session
/// settings (model, permission, cwd, ...) at its boundary, opens the ambient
/// session through the environment, and runs its steps inside; `agent` steps only make
/// sense in here.
struct InvokeAction: ForgeAction {
    enum Parameters: Int, ParameterSet {
        case model
        case effort
        case permission
        case environment
        case cwd
        case session
        case on
        case compact
        case compactMode
        case timeout
        case body
        
        // MARK: - Property
        var declared: Parameter {
            switch self {
            case .model:
                Parameter(name: "model", type: .optional(.string))
            
            case .effort:
                Parameter(name: "effort", type: .optional(.string))
            
            case .permission:
                Parameter(name: "permission", type: .optional(.string))
            
            case .environment:
                Parameter(name: "env_extra", type: .dictionary(key: .string, value: .string))
            
            case .cwd:
                Parameter(name: "cwd", type: .optional(.string))
            
            case .session:
                Parameter(name: "session", type: .optional(.named(ForgeVocabulary.sessionType)))
            
            case .on:
                Parameter(name: "on", type: .optional(.named(ForgeVocabulary.eventsType)))
            
            case .compact:
                Parameter(name: "compact", type: .optional(.named(ForgeVocabulary.compactionType)))
            
            case .compactMode:
                Parameter(name: "compact_mode", type: .optional(.named(ForgeVocabulary.compactionModeType)))
            
            case .timeout:
                Parameter(name: "timeout", type: .optional(.double))
            
            case .body:
                Parameter(
                    name: "body",
                    type: .procedure(ProcedureType(returns: InvokeAction.result, failing: .anything))
                )
            }
        }
        
        // MARK: - Initializer
        // MARK: - Public
        // MARK: - Private
    }
    
    // MARK: - Property
    /// What the body returns, which is what the session returns.
    static let result = TypeExpression.parameter(name: "Result")
    
    static let signature = Signature(of: Self.self, returns: result, failing: .anything, isolation: .isolated)
    
    // MARK: - Initializer
    // MARK: - Public
    func act(_ invocation: Invocation<Self>, in environment: ForgeEnvironment) async throws -> Warp.Value {
        // The body is a closure so that nothing in it runs before the session
        // is open.
        guard case let .procedure(body) = invocation[.body] else {
            throw RunRefused("invoke has no body")
        }
        
        let settings = AgentSessionSettings(
            model: invocation.string(.model),
            effort: invocation.string(.effort),
            permission: invocation.string(.permission),
            cwd: try await environment.capabilities.resources.folder(invocation.string(.cwd).map(environment.naming)),
            environment: try ValueBridge.strings(invocation[.environment]),
            session: try Self.session(invocation[.session]),
            compact: try Self.compaction(invocation[.compact]),
            compactMode: try Self.compactionMode(invocation[.compactMode])
        )
        
        let lifecycle = Self.lifecycle(of: invocation)
        
        return try await Deadline(seconds: ValueBridge.number(invocation[.timeout])).run {
            try await environment.capabilities.agent.withSession(settings, lifecycle: lifecycle) {
                try await invocation.call(body)
            }
        }
    }
    
    // MARK: - Private
    /// The handlers `on` holds, each under its event's name.
    private static func lifecycle(of invocation: Invocation<Self>) -> AgentSessionLifecycle {
        guard case let .struct(events) = invocation[.on] else { return AgentSessionLifecycle() }
        
        // Tells the texts of this invoke's `tool_end` from those of one it joins.
        let invoke = UUID()
        // The turn a handler is called for may be one of a run below this one.
        let frame = RunFrame.current
        let call: @Sendable (Closure, [Warp.Value]) async throws -> Warp.Value = { handler, values in
            try await frame.perform { try await invocation.call(handler, handing: values) }
        }
        var onSessionStart: AgentSessionLifecycle.Handler?
        var onContextStart: AgentSessionLifecycle.Handler?
        var onTurnStart: AgentSessionLifecycle.TurnStartHandler?
        var onTurnEnd: AgentSessionLifecycle.TurnEndHandler?
        var onToolStart: AgentSessionLifecycle.ToolStartHandler?
        var onToolEnd: AgentSessionLifecycle.ToolEndHandler?
        
        if let handler = closure(events["session_start"]) {
            onSessionStart = { _ = try await call(handler, []) }
        }
        
        if let handler = closure(events["context_start"]) {
            onContextStart = { _ = try await call(handler, []) }
        }
        
        if let handler = closure(events["turn_start"]) {
            onTurnStart = { prompt in _ = try await call(handler, [.string(prompt)]) }
        }
        
        if let handler = closure(events["turn_end"]) {
            onTurnEnd = { turn in _ = try await call(handler, [try turn.value(for: invoke)]) }
        }
        
        if let handler = closure(events["tool_start"]) {
            onToolStart = { use in
                try toolDecision(try await call(handler, [try use.value]))
            }
        }
        
        if let handler = closure(events["tool_end"]) {
            onToolEnd = { use, outcome, add in
                let returned = try await call(handler, [try use.value, try outcome.value])
                
                guard case let .string(text) = returned, !text.isEmpty else { return }
                
                await add(AddedContext(invoke: invoke, text: text))
            }
        }
        
        return AgentSessionLifecycle(
            onSessionStart: onSessionStart,
            onContextStart: onContextStart,
            onTurnStart: onTurnStart,
            onTurnEnd: onTurnEnd,
            onToolStart: onToolStart,
            onToolEnd: onToolEnd
        )
    }
    
    private static func closure(_ value: Warp.Value?) -> Closure? {
        guard case let .procedure(closure)? = value else { return nil }
        
        return closure
    }
    
    /// null is no decision on the call.
    private static func toolDecision(_ value: Warp.Value) throws -> ToolDecision? {
        guard case let .struct(decision) = value else { return nil }
        
        // A value of an enum carries its case's spelling.
        let allow: Warp.Name = "Forge.ToolDecision.allow"
        
        if decision.name == allow { return .allow }
        
        guard case let .string(reason)? = decision.values.first else {
            throw RunRefused("invoke: tool_start returned no case of \(ForgeVocabulary.toolDecisionType)")
        }
        
        return .deny(reason: reason)
    }
    
    /// null is a session of the invoke's own.
    private static func session(_ value: Warp.Value) throws -> SessionSelection? {
        guard case let .struct(session) = value else { return nil }
        
        // A value of an enum carries its case's spelling.
        let shared: Warp.Name = "Forge.Session.shared"
        
        if session.name == shared { return .shared }
        
        guard case let .string(name)? = session.values.first else {
            throw RunRefused("invoke: session is no case of \(ForgeVocabulary.sessionType)")
        }
        
        return .named(try SessionName(name))
    }
    
    private static func compaction(_ value: Warp.Value) throws -> CompactionPolicy? {
        guard value != .null else { return nil }
        guard case let .struct(compaction) = value else {
            throw RunRefused("invoke: compact is no case of \(ForgeVocabulary.compactionType)")
        }
        
        // A value of an enum carries its case's spelling.
        let auto: Warp.Name = "Forge.Compaction.auto"
        let none: Warp.Name = "Forge.Compaction.none"
        
        if compaction.name == auto { return .automatic }
        if compaction.name == none { return CompactionPolicy.none }
        
        guard case let .int(tokens)? = compaction.values.first else {
            throw RunRefused("invoke: compact's limit is no number of tokens")
        }
        
        return .limit(tokens)
    }
    
    private static func compactionMode(_ value: Warp.Value) throws -> CompactionMode? {
        guard value != .null else { return nil }
        // A value of an enum carries its case's spelling, whose last part is the case.
        guard
            case let .struct(written) = value,
            let name = written.name.description.split(separator: ".").last,
            let mode = CompactionMode(rawValue: String(name))
        else {
            throw RunRefused("invoke: compact_mode is no case of \(ForgeVocabulary.compactionModeType)")
        }
        
        return mode
    }
}
