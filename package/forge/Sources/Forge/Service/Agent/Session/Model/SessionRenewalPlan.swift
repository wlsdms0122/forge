//
//  SessionRenewalPlan.swift
//  Forge
//
//  Created by JSilver on 12/31/26.
//

import Foundation

/// The settings a session is moving to (or staying on) when it renews or
/// commits an in-place update.
struct SessionRenewalTarget: Sendable {
    // MARK: - Property
    let agent: Agent
    let provider: String
    let backend: any Backend
    let backendConfiguration: BackendConfiguration?
    let model: String?
    let effort: String?
    let permission: String?
    let compaction: CompactionPolicy
    let compactionMode: CompactionMode
    
    // MARK: - Initializer
    // MARK: - Public
    func apply(to record: inout SessionRecord) {
        record.provider = provider
        record.model = model
        record.effort = effort
        record.permission = permission
        record.compact = compaction
        record.compactMode = compactionMode
    }
    
    // MARK: - Private
}

/// The prior backing conversation that may still be asked to summarize itself
/// before a renewal replaces it.
struct SessionRenewalOrigin: Sendable {
    // MARK: - Property
    let agent: Agent
    let provider: String
    let backend: any Backend
    let backendConfiguration: BackendConfiguration?
    let handle: any BackendSession
    
    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}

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
