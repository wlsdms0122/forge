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
    
    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}
