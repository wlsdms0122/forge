//
//  ChildProcessUnstarted.swift
//  Forge
//
//  Created by JSilver on 12/27/26.
//

import Foundation

/// No process came of a command.
struct ChildProcessUnstarted: ForgeError {
    // MARK: - Property
    let message: String
    
    // MARK: - Initializer
    init(_ message: String) {
        self.message = message
    }
    
    // MARK: - Public
    // MARK: - Private
}
