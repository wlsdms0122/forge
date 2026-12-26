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
    /// A subagent made the call, not the agent of the turn.
    let isSubagents: Bool
    
    // MARK: - Initializer
    init(
        id: String,
        name: String,
        input: JSONValue,
        command: String? = nil,
        isSubagents: Bool = false
    ) {
        self.id = id
        self.name = name
        self.input = input
        self.command = command
        self.isSubagents = isSubagents
    }
    
    /// What a turn's record holds of the start of one of its calls. A record
    /// without the backend's name for the call has none to tell it by.
    init(_ event: ToolEvent) {
        let input = event.input.flatMap { input in
            try? JSONDecoder().decode(JSONValue.self, from: Data(input.utf8))
        }
        
        self.init(
            id: event.id ?? "",
            name: event.name ?? "",
            input: input ?? event.input.map { input in .string(input) } ?? .null,
            command: event.command,
            isSubagents: event.isSubagents
        )
    }
    
    // MARK: - Public
    // MARK: - Private
}
