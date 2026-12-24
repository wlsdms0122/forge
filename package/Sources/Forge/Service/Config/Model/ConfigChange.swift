//
//  ConfigChange.swift
//  Forge
//
//  Created by JSilver on 12/25/26.
//

import Foundation

/// The keys of the report a config read again differs in, sorted.
struct ConfigChange: Sendable, Equatable {
    // MARK: - Property
    /// The keys whose value is in force from here on.
    let applied: [String]
    /// The keys whose value is in force once the daemon restarts.
    let restart: [String]
    
    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}
