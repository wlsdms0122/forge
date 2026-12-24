//
//  ToolUse.swift
//  Forge
//
//  Created by JSilver on 12/1/26.
//

import Foundation

/// One call of a tool by the agent of a turn.
struct ToolUse: Sendable, Equatable {
    // MARK: - Property
    /// The backend's name for the call, which tells it from the others of its turn.
    let id: String
    /// The backend's own name for the tool.
    let name: String
    /// What the agent called it with, as the backend holds it.
    let input: JSONValue
    /// The command line, where the call runs one.
    let command: String?
    
    // MARK: - Initializer
    init(
        id: String,
        name: String,
        input: JSONValue,
        command: String? = nil
    ) {
        self.id = id
        self.name = name
        self.input = input
        self.command = command
    }
    
    // MARK: - Public
    // MARK: - Private
}
