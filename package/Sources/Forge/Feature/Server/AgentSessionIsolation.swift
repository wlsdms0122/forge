//
//  AgentSessionIsolation.swift
//  Forge
//
//  Created by JSilver on 12/28/26.
//

import Foundation

/// A piece of a fan-out speaks to no agent session it did not open.
struct AgentSessionIsolation: ConcurrentWorkIsolating {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Public
    func isolate<T: Sendable>(_ work: @Sendable () async throws -> T) async throws -> T {
        try await AgentSession.apart(work)
    }
    
    // MARK: - Private
}
