//
//  QuotaWindowEntry.swift
//  Forge
//
//  Created by JSilver on 12/31/26.
//

import Foundation

/// One rate-limit window within a quota group.
struct QuotaWindowEntry: Sendable, Equatable {
    // MARK: - Property
    let window: String
    /// Fraction of the quota remaining in `0.0...1.0`; nil where unknown or past `resetsAt`.
    let remaining: Double?
    let resetsAt: Date?
    let observedAt: Date?
    
    // MARK: - Initializer
    init(
        window: String,
        remaining: Double?,
        resetsAt: Date? = nil,
        observedAt: Date? = nil
    ) {
        self.window = window
        self.remaining = remaining
        self.resetsAt = resetsAt
        self.observedAt = observedAt
    }
    
    // MARK: - Public
    // MARK: - Private
}
