//
//  AntigravitySessionRecord.swift
//  Forge
//
//  Created by JSilver on 12/31/26.
//

import Foundation

/// What finds a session's conversation again in a later process.
struct AntigravitySessionRecord: Sendable, Equatable, Codable {
    enum CodingKeys: String, CodingKey {
        case conversationIdentifier = "conversation_id"
        case agentName = "agent"
        case turnIndex = "turn_index"
    }
    
    // MARK: - Property
    let conversationIdentifier: String?
    let agentName: String?
    let turnIndex: Int
    
    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}
