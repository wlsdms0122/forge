//
//  AgentTurn.swift
//  Forge
//
//  Created by JSilver on 12/1/26.
//

import Foundation

// One turn of a session, as it ended.
struct AgentTurn: Sendable {
    // MARK: - Property
    let prompt: String
    let isFailed: Bool
    // What the turn returned, or the message of its failure.
    let text: String
    // The tool calls the turn's record holds, in the order they started;
    // none for a turn that failed, which leaves no record.
    let tools: [ToolCall]
    
    // MARK: - Initializer
    init(prompt: String, isFailed: Bool, text: String, tools: [ToolCall] = []) {
        self.prompt = prompt
        self.isFailed = isFailed
        self.text = text
        self.tools = tools
    }

    // MARK: - Public
    // MARK: - Private
}
