//
//  AgentSessionLifecycle.swift
//  Forge
//
//  Created by JSilver on 11/23/26.
//

import Foundation

// The handlers an invoke brings for the events of its session, of the turns
// its body sends and of the tool calls of every turn the session runs.
struct AgentSessionLifecycle: Sendable {
    typealias Handler = @Sendable () async throws -> Void
    typealias TurnStartHandler = @Sendable (String) async throws -> Void
    typealias TurnEndHandler = @Sendable (AgentTurn) async throws -> Void
    typealias ToolStartHandler = @Sendable (ToolUse) async throws -> ToolDecision?
    typealias ToolEndHandler = @Sendable (ToolUse, ToolOutcome) async throws -> Void
    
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
    
    // The lifecycle of an invoke that joins a session an invoke around it
    // holds: its own handlers, and that one's where it brings none.
    func joining(_ outer: AgentSessionLifecycle) -> AgentSessionLifecycle {
        AgentSessionLifecycle(
            onSessionStart: onSessionStart ?? outer.onSessionStart,
            onContextStart: onContextStart ?? outer.onContextStart,
            onTurnStart: onTurnStart ?? outer.onTurnStart,
            onTurnEnd: onTurnEnd ?? outer.onTurnEnd,
            onToolStart: onToolStart ?? outer.onToolStart,
            onToolEnd: onToolEnd ?? outer.onToolEnd
        )
    }
    
    // MARK: - Private
}
