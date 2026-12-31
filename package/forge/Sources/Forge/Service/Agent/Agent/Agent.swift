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
    /// How deeply the model thinks, handed to the backend as written.
    let effort: String?
    /// The name of what the agent is let do, which each backend has its own words for.
    let permission: String?
    let workingDirectory: String?
    let environment: [String: String]
    
    var provider: String? { model?.provider }
    
    // MARK: - Initializer
    init(
        model: String?,
        effort: String? = nil,
        permission: String? = nil,
        workingDirectory: String? = nil,
        environment: [String: String] = [:]
    ) throws {
        self.model = try model.map(ModelReference.init)
        self.effort = effort
        self.permission = permission
        self.workingDirectory = workingDirectory
        self.environment = environment
    }
    
    // MARK: - Public
    // MARK: - Private
}
