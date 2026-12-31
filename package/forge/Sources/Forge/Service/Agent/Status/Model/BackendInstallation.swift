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
    
    // MARK: - Initializer
    init(
        installed: Bool,
        version: String?,
        observedAt: Date
    ) {
        self.installed = installed
        self.version = version
        self.observedAt = observedAt
    }
    
    // MARK: - Public
    // MARK: - Private
}
