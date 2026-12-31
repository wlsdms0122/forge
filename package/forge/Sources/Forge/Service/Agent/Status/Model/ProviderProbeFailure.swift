//
//  ProviderProbeFailure.swift
//  Forge
//
//  Created by JSilver on 12/31/26.
//

import Foundation

/// A recorded failure from a status probe, attached beside the last known value.
struct ProviderProbeFailure: Sendable, Equatable {
    // MARK: - Property
    let code: ProviderProbeErrorCode
    let message: String
    let at: Date
    
    // MARK: - Initializer
    init(code: ProviderProbeErrorCode, message: String, at: Date) {
        self.code = code
        self.message = message
        self.at = at
    }
    
    // MARK: - Public
    func json() -> JSONValue {
        [
            "code": .string(code.rawValue),
            "message": .string(message),
            "at": .string(ISO8601.string(at))
        ]
    }
    
    // MARK: - Private
}
