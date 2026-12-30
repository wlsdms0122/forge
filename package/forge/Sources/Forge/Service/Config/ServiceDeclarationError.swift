//
//  ServiceDeclarationError.swift
//  Forge
//
//  Created by JSilver on 12/30/26.
//

import Foundation

/// Why a table declares no service, though it reads.
struct ServiceDeclarationError: ForgeError {
    // MARK: - Property
    let message: String
    
    // MARK: - Initializer
    init(_ message: String) {
        self.message = message
    }
    
    // MARK: - Public
    // MARK: - Private
}
