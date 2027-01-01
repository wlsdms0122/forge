//
//  AntigravitySession.swift
//  Forge
//
//  Created by JSilver on 12/31/26.
//

import Foundation

final class AntigravitySession: BackendSession, @unchecked Sendable {
    // MARK: - Property
    /// The name `agy` gave the conversation, nil until a turn starts it.
    var conversationIdentifier: String?
    /// The agent the conversation was opened with, nil for agy's own.
    var agentName: String?
    var turnIndex: Int
    /// agy said that it runs Forge's hooks under the session's permission.
    var hasConfirmedHooks = false
    
    // MARK: - Initializer
    init(
        conversationIdentifier: String? = nil,
        agentName: String? = nil,
        turnIndex: Int = 0
    ) {
        self.conversationIdentifier = conversationIdentifier
        self.agentName = agentName
        self.turnIndex = turnIndex
    }
    
    // MARK: - Public
    // MARK: - Private
}
