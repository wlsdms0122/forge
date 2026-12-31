//
//  ClaudeAgentConfiguration.swift
//  Forge
//
//  Created by JSilver on 8/9/26.
//

import Foundation

struct ClaudeAgentConfiguration: Sendable, Equatable {
    // MARK: - Property
    let model: String?
    let effort: String?
    let workingDirectory: String?
    let environment: [String: String]
    let permissionArguments: [String]
    
    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}
