//
//  BackendLogin.swift
//  Forge
//
//  Created by JSilver on 12/31/26.
//

import Foundation

/// Whether a backend has an active login, its subscription plan, and when it expires.
struct BackendLogin: Sendable, Equatable {
    // MARK: - Property
    let loggedIn: Bool
    let plan: String?
    let expiresAt: Date?
    let observedAt: Date
    let native: [String: JSONValue]
    
    // MARK: - Initializer
    init(
        loggedIn: Bool,
        plan: String? = nil,
        expiresAt: Date? = nil,
        observedAt: Date,
        native: [String: JSONValue] = [:]
    ) {
        self.loggedIn = loggedIn
        self.plan = plan
        self.expiresAt = expiresAt
        self.observedAt = observedAt
        self.native = native
    }
    
    // MARK: - Public
    // MARK: - Private
}
