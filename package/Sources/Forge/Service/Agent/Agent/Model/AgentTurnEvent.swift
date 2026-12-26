//
//  AgentTurnEvent.swift
//  Forge
//
//  Created by JSilver on 12/25/26.
//

import Foundation

/// What happens in a turn a backend runs, as it happens.
enum AgentTurnEvent: Sendable, Equatable {
    /// One text the agent of the turn wrote, whole and not empty.
    case message(String)
    case toolStarted(ToolUse)
    case toolEnded(ToolUse, ToolOutcome)
    /// The agent was handed a text a `tool_end` handler returned at this call.
    case contextAdded(ToolUse, String)
    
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
