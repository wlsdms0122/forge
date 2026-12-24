//
//  BackendHookUnsupported.swift
//  Forge
//
//  Created by JSilver on 12/24/26.
//

import Foundation

/// A tool handler needs of its backend's hooks what they do not do.
struct BackendHookUnsupported: ForgeError {
    // MARK: - Property
    let message: String
    
    // MARK: - Initializer
    init(_ message: String) {
        self.message = message
    }
    
    // MARK: - Public
    // MARK: - Private
}
