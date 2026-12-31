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
    
    // MARK: - Initializer
    init(
        loggedIn: Bool,
        plan: String? = nil,
        expiresAt: Date? = nil,
        observedAt: Date
    ) {
        self.loggedIn = loggedIn
        self.plan = plan
        self.expiresAt = expiresAt
        self.observedAt = observedAt
    }
    
    // MARK: - Public
    // MARK: - Private
}
