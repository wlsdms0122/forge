//
//  InvokeConfiguration.swift
//  Forge
//
//  Created by JSilver on 12/25/26.
//

import Foundation

/// What an invoke takes of the daemon's configuration as it opens its session.
/// What each permission means is in the backends.
struct InvokeConfiguration: Sendable {
    // MARK: - Property
    let backends: BackendRegistry
    let compaction: CompactionSettings
    
    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}
