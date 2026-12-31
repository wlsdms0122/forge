//
//  AntigravityAgentConfiguration.swift
//  Forge
//
//  Created by JSilver on 12/31/26.
//

import Foundation

struct AntigravityAgentConfiguration: Sendable {
    // MARK: - Property
    let model: String?
    let effort: String?
    let workingDirectory: String?
    let environment: [String: String]
    let permissionArguments: [String]
    
    /// The agent of agy's the permission names, nil where agy runs its own.
    var agentName: String? {
        permissionArguments.lastIndex(of: "--agent").flatMap { index in
            permissionArguments.indices.contains(index + 1) ? permissionArguments[index + 1] : nil
        }
    }
    
    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}
