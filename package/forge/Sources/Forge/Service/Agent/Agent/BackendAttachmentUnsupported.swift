//
//  BackendAttachmentUnsupported.swift
//  Forge
//
//  Created by JSilver on 12/25/26.
//

import Foundation

/// A turn goes with a file of a kind its backend does not take.
struct BackendAttachmentUnsupported: ForgeError {
    // MARK: - Property
    let message: String
    
    // MARK: - Initializer
    init(_ message: String) {
        self.message = message
    }
    
    // MARK: - Public
    // MARK: - Private
}
