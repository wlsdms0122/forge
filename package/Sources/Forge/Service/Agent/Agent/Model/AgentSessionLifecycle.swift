//
//  AgentSessionLifecycle.swift
//  Forge
//
//  Created by JSilver on 11/23/26.
//

import Foundation

// The handlers an invoke brings for the events of its session and of the
// turns its body sends.
struct AgentSessionLifecycle: Sendable {
    typealias Handler = @Sendable () async throws -> Void
    typealias TurnStartHandler = @Sendable (String) async throws -> Void
    typealias TurnEndHandler = @Sendable (AgentTurn) async throws -> Void
    
    // MARK: - Property
    let onSessionStart: Handler?
    let onContextStart: Handler?
    let onTurnStart: TurnStartHandler?
    let onTurnEnd: TurnEndHandler?
    
    // MARK: - Initializer
    init(
        onSessionStart: Handler? = nil,
        onContextStart: Handler? = nil,
        onTurnStart: TurnStartHandler? = nil,
        onTurnEnd: TurnEndHandler? = nil
    ) {
        self.onSessionStart = onSessionStart
        self.onContextStart = onContextStart
        self.onTurnStart = onTurnStart
        self.onTurnEnd = onTurnEnd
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
            onTurnEnd: onTurnEnd ?? outer.onTurnEnd
        )
    }
    
    // MARK: - Private
}
