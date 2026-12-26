//
//  AddedContext.swift
//  Forge
//
//  Created by JSilver on 12/25/26.
//

import Foundation

/// A text a `tool_end` handler returned for the agent that made the call.
struct AddedContext: Sendable, Equatable {
    // MARK: - Property
    /// The invoke that brought the handler.
    let invoke: UUID
    let text: String
    
    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}
