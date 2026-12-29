//
//  Agent.swift
//  Forge
//
//  Created by JSilver on 8/8/26.
//

import Foundation

struct Agent: Sendable, Equatable {
    // MARK: - Property
    let model: ModelReference?
    /// The name of what the agent is let do, which each backend has its own words for.
    let permission: String?
    let workingDirectory: String?
    let environment: [String: String]
    
    var provider: String? { model?.provider }
    
    // MARK: - Initializer
    init(
        model: String?,
        permission: String? = nil,
        workingDirectory: String? = nil,
        environment: [String: String] = [:]
    ) throws {
        self.model = try model.map(ModelReference.init)
        self.permission = permission
        self.workingDirectory = workingDirectory
        self.environment = environment
    }
    
    // MARK: - Public
    // MARK: - Private
}
