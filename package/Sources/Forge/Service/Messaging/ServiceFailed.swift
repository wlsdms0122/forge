//
//  ServiceFailed.swift
//  Forge
//
//  Created by JSilver on 10/25/26.
//

import Foundation

// A message a service gave no result for: it answered with an error, whose
// message this is, or with what is not an object.
struct ServiceFailed: ForgeError {
    // MARK: - Property
    let message: String

    // MARK: - Initializer
    init(_ message: String) {
        self.message = message
    }

    // MARK: - Public
    // MARK: - Private
}
