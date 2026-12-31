//
//  AgentSessionSettings.swift
//  Forge
//
//  Created by JSilver on 8/9/26.
//

import Foundation

struct AgentSessionSettings: Sendable {
    // MARK: - Property
    let model: String?
    let effort: String?
    let permission: String?
    let cwd: String?
    let environment: [String: String]
    // nil for a session of the invoke's own, which ends with it.
    let session: SessionSelection?
    let compact: CompactionPolicy
    let compactMode: CompactionMode
    
    // MARK: - Initializer
    init(
        model: String? = nil,
        effort: String? = nil,
        permission: String? = nil,
        cwd: String? = nil,
        environment: [String: String] = [:],
        session: SessionSelection? = nil,
        compact: CompactionPolicy = .automatic,
        compactMode: CompactionMode = .automatic
    ) {
        self.model = model
        self.effort = effort
        self.permission = permission
        self.cwd = cwd
        self.environment = environment
        self.session = session
        self.compact = compact
        self.compactMode = compactMode
    }
    
    // MARK: - Public
    // MARK: - Private
}
