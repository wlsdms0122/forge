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
    let configurations: [String: BackendConfiguration]
    let defaultModel: ModelReference?
    let compaction: CompactionSettings
    
    // MARK: - Initializer
    init(
        backends: BackendRegistry,
        configurations: [String: BackendConfiguration] = [:],
        defaultModel: ModelReference? = nil,
        compaction: CompactionSettings
    ) {
        self.backends = backends
        self.configurations = configurations
        self.defaultModel = defaultModel
        self.compaction = compaction
    }
    
    // MARK: - Public
    // MARK: - Private
}
