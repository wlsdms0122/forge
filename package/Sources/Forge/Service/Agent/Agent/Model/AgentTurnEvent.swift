//
//  AgentTurnEvent.swift
//  Forge
//
//  Created by JSilver on 12/25/26.
//

import Foundation

/// What a backend tells of the turn it runs, as it happens.
enum AgentTurnEvent: Sendable, Equatable {
    /// One text the agent of the turn wrote, whole and not empty.
    case message(String)
    case toolStarted(ToolUse)
    case toolEnded(ToolUse, ToolOutcome)
    
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Public
    /// The event, with the end of a call of these names marked as denied.
    func denying(_ calls: Set<String>) -> AgentTurnEvent {
        guard case let .toolEnded(use, outcome) = self, calls.contains(use.id) else { return self }
        
        return .toolEnded(use, ToolOutcome(status: .denied, output: outcome.output))
    }
    
    // MARK: - Private
}
