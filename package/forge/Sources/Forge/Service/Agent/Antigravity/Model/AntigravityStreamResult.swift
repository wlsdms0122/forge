//
//  AntigravityStreamResult.swift
//  Forge
//
//  Created by JSilver on 12/31/26.
//

import Foundation

/// What `agy` wrote of one turn.
struct AntigravityStreamResult: Sendable, Equatable {
    // MARK: - Property
    var conversationIdentifier: String?
    /// The last answer, empty where the turn ended at a tool.
    var finalText = ""
    var toolEvents: [ToolEvent] = []
    /// What every request of the turn used.
    var usage: AgentUsage?
    /// What the next request reads, unknown past a compaction.
    var contextTokens: Int?
    /// Why the turn failed, as `agy` says it.
    var failure: String?
    var sawResult = false
    var sawCompaction = false
    var malformedLineCount = 0
    
    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}
