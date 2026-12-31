//
//  BackendInstallation.swift
//  Forge
//
//  Created by JSilver on 12/31/26.
//

import Foundation

/// Whether a backend's executable is present and its version number.
struct BackendInstallation: Sendable, Equatable {
    // MARK: - Property
    let installed: Bool
    let version: String?
    let observedAt: Date
    let native: [String: JSONValue]
    
    // MARK: - Initializer
    init(
        installed: Bool,
        version: String?,
        observedAt: Date,
        native: [String: JSONValue] = [:]
    ) {
        self.installed = installed
        self.version = version
        self.observedAt = observedAt
        self.native = native
    }
    
    // MARK: - Public
    // MARK: - Private
}
