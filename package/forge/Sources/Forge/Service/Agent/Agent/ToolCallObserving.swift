//
//  ToolCallObserving.swift
//  Forge
//
//  Created by JSilver on 12/1/26.
//

import Foundation

/// Where a backend tells of the tool calls of the turn it runs.
protocol ToolCallObserving: Sendable {
    /// A tool is about to run. The answer is the decision on the call, nil
    /// where there is none. A failure ends the turn, and the tool does not run.
    func toolWillStart(_ use: ToolUse) async throws -> ToolDecision?
    
    /// A tool the backend ran ended. A failure ends the turn.
    func toolDidEnd(_ use: ToolUse, outcome: ToolOutcome) async throws
    
    /// The backend's record shows the call of this name over. It says nothing
    /// new of a call whose end was told, and a failure ends the turn.
    func toolDidEnd(id: String, outcome: ToolOutcome) async throws
    
    /// What the agent of this call is to read now that it is over, nil where
    /// there is nothing. A backend that asks hands it over: with the answer
    /// that ends the call, its denial among them, or with one ahead of the
    /// agent's next request. `limit` is the most its answer carries, in UTF-16
    /// units, nil where the backend sets none. A text that does not fit is not
    /// taken.
    func takeContext(endedBy use: ToolUse, limit: Int?) async -> String?
    
    /// The backend's process is over, so no answer reaches its agent any more.
    /// It may still tell of the ends of calls the process left open.
    func processDidEnd() async
}
