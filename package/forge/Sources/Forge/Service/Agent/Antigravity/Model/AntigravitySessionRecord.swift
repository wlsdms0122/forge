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
        case folderName = "folder"
    }
    
    // MARK: - Property
    let conversationIdentifier: String?
    let agentName: String?
    let turnIndex: Int
    /// Nil in a record written before the name was kept.
    let folderName: String?
    
    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}
