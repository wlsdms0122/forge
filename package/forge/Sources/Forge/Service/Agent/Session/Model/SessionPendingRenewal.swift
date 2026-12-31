//
//  SessionPendingRenewal.swift
//  Forge
//
//  Created by JSilver on 12/31/26.
//

import Foundation

/// A deferred renewal scheduled as an invoke enters a kept session whose
/// backing conversation cannot continue under the invoke's settings.
struct SessionPendingRenewal: Sendable {
    // MARK: - Property
    let target: SessionRenewalTarget
    let origin: SessionRenewalOrigin?
    
    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}
