//
//  ServiceUnavailable.swift
//  Forge
//
//  Created by JSilver on 12/24/26.
//

import Foundation

// A message no service is there to answer: none of the name is registered, or
// the one that held the message left before it answered.
struct ServiceUnavailable: ForgeError {
    // MARK: - Property
    let message: String

    // MARK: - Initializer
    init(_ message: String) {
        self.message = message
    }

    // MARK: - Public
    // MARK: - Private
}
