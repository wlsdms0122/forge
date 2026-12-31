//
//  StreamParseResult.swift
//  Forge
//
//  Created by JSilver on 8/9/26.
//

import Foundation

struct StreamParseResult: Sendable, Equatable {
    // MARK: - Property
    var finalText: String
    var toolEvents: [ToolEvent]
    var usage: StreamUsage?
    var malformedLineCount: Int = 0
    var sawTerminalResult: Bool = false
    /// What the last request of the turn read in and answered: the conversation's size as the turn ended.
    var contextTokens: Int?
    /// Whether the conversation was compacted during the turn.
    var sawCompaction: Bool = false
    /// Whether claude left the conversation for an empty one during the turn.
    var sawReset: Bool = false
    /// The conversation the turn ended in.
    var sessionID: String?
    /// Quota reported by `rate_limit_event` frames during the turn.
    var quota: QuotaSnapshot?
    
    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}
