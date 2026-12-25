//
//  AgentSessionLifecycle.swift
//  Forge
//
//  Created by JSilver on 11/23/26.
//

import Foundation

/// The handlers an invoke brings for the events of its session, of the turns
/// its body sends and of the tool calls of every turn the session runs.
struct AgentSessionLifecycle: Sendable {
    typealias Handler = @Sendable () async throws -> Void
    typealias TurnStartHandler = @Sendable (String) async throws -> Void
    typealias TurnEndHandler = @Sendable (AgentTurn) async throws -> Void
    typealias ToolStartHandler = @Sendable (ToolUse) async throws -> ToolDecision?
    /// `add` takes what the handler has for the agent that made the call.
    typealias ToolEndHandler = @Sendable (
        _ use: ToolUse,
        _ outcome: ToolOutcome,
        _ add: @escaping AddedContextHandler
    ) async throws -> Void
    typealias AddedContextHandler = @Sendable (AddedContext) async -> Void
    typealias DroppedFailureHandler = @Sendable (_ event: String, _ error: any Error) async -> Void
    
    // MARK: - Property
    let onSessionStart: Handler?
    let onContextStart: Handler?
    let onTurnStart: TurnStartHandler?
    let onTurnEnd: TurnEndHandler?
    let onToolStart: ToolStartHandler?
    let onToolEnd: ToolEndHandler?
    
    var hasToolHandler: Bool { onToolStart != nil || onToolEnd != nil }
    
    // MARK: - Initializer
    init(
        onSessionStart: Handler? = nil,
        onContextStart: Handler? = nil,
        onTurnStart: TurnStartHandler? = nil,
        onTurnEnd: TurnEndHandler? = nil,
        onToolStart: ToolStartHandler? = nil,
        onToolEnd: ToolEndHandler? = nil
    ) {
        self.onSessionStart = onSessionStart
        self.onContextStart = onContextStart
        self.onTurnStart = onTurnStart
        self.onTurnEnd = onTurnEnd
        self.onToolStart = onToolStart
        self.onToolEnd = onToolEnd
    }
    
    // MARK: - Public
    func handler(for event: AgentSessionEvent) -> Handler? {
        switch event {
        case .sessionStart:
            onSessionStart
        
        case .contextStart:
            onContextStart
        }
    }
    
    /// The lifecycle of an invoke that joins a session an invoke around it
    /// holds: that one's handler of each event, then its own. An end event
    /// throws one failure, and `onDroppedFailure` is handed the other.
    func joining(
        _ outer: AgentSessionLifecycle,
        onDroppedFailure: @escaping DroppedFailureHandler
    ) -> AgentSessionLifecycle {
        AgentSessionLifecycle(
            onSessionStart: Self.chain(outer.onSessionStart, onSessionStart),
            onContextStart: Self.chain(outer.onContextStart, onContextStart),
            onTurnStart: Self.chain(outer.onTurnStart, onTurnStart),
            onTurnEnd: Self.chain(outer.onTurnEnd, onTurnEnd, onDroppedFailure: onDroppedFailure),
            onToolStart: Self.chain(outer.onToolStart, onToolStart),
            onToolEnd: Self.chain(outer.onToolEnd, onToolEnd, onDroppedFailure: onDroppedFailure)
        )
    }
    
    // MARK: - Private
    private static func chain(_ first: Handler?, _ second: Handler?) -> Handler? {
        guard let first else { return second }
        guard let second else { return first }
        
        return {
            try await first()
            try await second()
        }
    }
    
    private static func chain(_ first: TurnStartHandler?, _ second: TurnStartHandler?) -> TurnStartHandler? {
        guard let first else { return second }
        guard let second else { return first }
        
        return { prompt in
            try await first(prompt)
            try await second(prompt)
        }
    }
    
    private static func chain(
        _ first: TurnEndHandler?,
        _ second: TurnEndHandler?,
        onDroppedFailure: @escaping DroppedFailureHandler
    ) -> TurnEndHandler? {
        guard let first else { return second }
        guard let second else { return first }
        
        return { turn in
            try await ending(
                { try await first(turn) },
                then: { try await second(turn) },
                onDroppedFailure: { error in await onDroppedFailure("turn_end", error) }
            )
        }
    }
    
    /// A denial stands whoever gave it, and the first is asked first: the
    /// second cannot run what the first denied.
    private static func chain(_ first: ToolStartHandler?, _ second: ToolStartHandler?) -> ToolStartHandler? {
        guard let first else { return second }
        guard let second else { return first }
        
        return { use in
            let decision = try await first(use)
            if case .deny = decision { return decision }
            
            return try await second(use) ?? decision
        }
    }
    
    private static func chain(
        _ first: ToolEndHandler?,
        _ second: ToolEndHandler?,
        onDroppedFailure: @escaping DroppedFailureHandler
    ) -> ToolEndHandler? {
        guard let first else { return second }
        guard let second else { return first }
        
        return { use, outcome, add in
            try await ending(
                { try await first(use, outcome, add) },
                then: { try await second(use, outcome, add) },
                onDroppedFailure: { error in await onDroppedFailure("tool_end", error) }
            )
        }
    }
    
    /// An end handler is owed its call whatever the one before it did, so the
    /// second runs past the first's failure, which is then the failure of
    /// both. A failure of the second there is dropped.
    private static func ending(
        _ first: Handler,
        then second: Handler,
        onDroppedFailure: @Sendable (any Error) async -> Void
    ) async throws {
        do {
            try await first()
        } catch {
            do {
                try await second()
            } catch let dropped {
                await onDroppedFailure(dropped)
            }
            
            throw error
        }
        
        try await second()
    }
}
