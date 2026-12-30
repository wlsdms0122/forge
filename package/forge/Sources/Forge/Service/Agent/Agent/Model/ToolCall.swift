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
    /// What a `tool_end` handler returned at the call's end and the agent was handed.
    let addedContext: String?
    
    // MARK: - Initializer
    init(use: ToolUse, outcome: ToolOutcome, addedContext: String? = nil) {
        self.use = use
        self.outcome = outcome
        self.addedContext = addedContext
    }
    
    /// What a turn's record holds of one of its calls, its texts cut short.
    init(_ event: ToolEvent) {
        let outcome = ToolOutcome(event)
        
        self.init(
            use: ToolUse(event),
            outcome: ToolOutcome(status: outcome.status, output: String(outcome.output.prefix(300))),
            addedContext: event.addedContext.map { context in String(context.prefix(300)) }
        )
    }
    
    // MARK: - Public
    // MARK: - Private
}
