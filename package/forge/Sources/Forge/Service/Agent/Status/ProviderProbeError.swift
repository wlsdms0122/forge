//
//  ProviderProbeError.swift
//  Forge
//
//  Created by JSilver on 12/31/26.
//

import Foundation

/// Failure raised while probing a backend's status.
struct ProviderProbeError: ForgeError, Equatable {
    // MARK: - Property
    let code: ProviderProbeErrorCode
    let message: String
    
    // MARK: - Initializer
    init(code: ProviderProbeErrorCode, message: String) {
        self.code = code
        self.message = message
    }
    
    // MARK: - Public
    // MARK: - Private
}
