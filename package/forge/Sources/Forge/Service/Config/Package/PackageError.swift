//
//  PackageError.swift
//  Forge
//
//  Created by JSilver on 12/30/26.
//

import Foundation

/// Why a folder is no package this daemon reads.
struct PackageError: ForgeError {
    // MARK: - Property
    let message: String
    
    // MARK: - Initializer
    init(_ message: String) {
        self.message = message
    }
    
    // MARK: - Public
    // MARK: - Private
}
