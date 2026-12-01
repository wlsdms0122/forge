//
//  BackendHookUnknown.swift
//  Forge
//
//  Created by JSilver on 12/1/26.
//

import Foundation

struct BackendHookUnknown: ForgeError {
    // MARK: - Property
    let message: String

    // MARK: - Initializer
    init(_ message: String) {
        self.message = message
    }

    // MARK: - Public
    // MARK: - Private
}
