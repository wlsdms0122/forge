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
    // What the turn answered before its last answer.
    var interimAnswers: [StreamAnswer] = []
    var toolEvents: [ToolEvent]
    var usage: StreamUsage?
    var malformedLineCount: Int = 0
    var sawTerminalResult: Bool = false
    // What the last request of the turn read in and answered: the conversation's size as the turn ended.
    var contextTokens: Int?
    // Whether the conversation was compacted during the turn.
    var sawCompaction: Bool = false

    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}
