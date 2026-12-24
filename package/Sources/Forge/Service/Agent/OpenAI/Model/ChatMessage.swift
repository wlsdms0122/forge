//
//  ChatMessage.swift
//  Forge
//
//  Created by JSilver on 8/9/26.
//

import Foundation

struct ChatMessage: Sendable, Equatable, Codable {
    enum Role: String, Sendable, Equatable, Codable {
        case system
        case user
        case assistant
        case tool
    }
    
    enum CodingKeys: String, CodingKey {
        case role
        case content
        case toolCalls = "tool_calls"
        case toolCallID = "tool_call_id"
    }
    
    // MARK: - Property
    let role: Role
    let content: ChatContent
    let toolCalls: [ChatToolCall]
    let toolCallID: String?
    
    // MARK: - Initializer
    init(
        role: Role,
        content: ChatContent,
        toolCalls: [ChatToolCall] = [],
        toolCallID: String? = nil
    ) {
        self.role = role
        self.content = content
        self.toolCalls = toolCalls
        self.toolCallID = toolCallID
    }
    
    init(
        role: Role,
        content: String,
        toolCalls: [ChatToolCall] = [],
        toolCallID: String? = nil
    ) {
        self.init(role: role, content: .text(content), toolCalls: toolCalls, toolCallID: toolCallID)
    }
    
    // MARK: - Public
    // MARK: - Private
}
