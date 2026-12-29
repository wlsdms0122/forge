//
//  PermissionDeclarationError.swift
//  Forge
//
//  Created by JSilver on 12/24/26.
//

import Foundation

/// A permission whose words for a backend cannot be handed to it.
struct PermissionDeclarationError: ForgeError {
    // MARK: - Property
    let message: String
    
    // MARK: - Initializer
    init(_ message: String) {
        self.message = message
    }
    
    // MARK: - Public
    // MARK: - Private
}
