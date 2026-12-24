//
//  CodexCallRecord.swift
//  Forge
//
//  Created by JSilver on 12/24/26.
//

import Foundation

/// What a thread's rollout holds of one tool call.
struct CodexCallRecord: Sendable, Equatable {
    // MARK: - Property
    /// How the tool ended; nil while it has not, and where it never ran.
    var outcome: ToolOutcome?
    /// What the agent read as the call's result, which a call made inside
    /// another tool has none of.
    var answer: String?
    
    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}
