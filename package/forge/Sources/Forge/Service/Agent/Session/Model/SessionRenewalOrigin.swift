//
//  SessionRenewalOrigin.swift
//  Forge
//
//  Created by JSilver on 12/31/26.
//

import Foundation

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
