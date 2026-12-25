//
//  ToolCall.swift
//  Forge
//
//  Created by JSilver on 12/1/26.
//

import Foundation

/// One tool call of a turn that is over: the call and how it ended.
struct ToolCall: Sendable, Equatable {
    // MARK: - Property
    let use: ToolUse
    let outcome: ToolOutcome
    
    // MARK: - Initializer
    init(use: ToolUse, outcome: ToolOutcome) {
        self.use = use
        self.outcome = outcome
    }
    
    /// What a turn's record holds of one of its calls, its output cut short.
    init(_ event: ToolEvent) {
        let outcome = ToolOutcome(event)
        
        self.init(
            use: ToolUse(event),
            outcome: ToolOutcome(status: outcome.status, output: String(outcome.output.prefix(300)))
        )
    }
    
    // MARK: - Public
    // MARK: - Private
}
