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
    let workingDirectory: String?
    let environment: [String: String]
    let permissionArguments: [String]
    
    /// The agent of agy's the permission names, nil where agy runs its own.
    var agentName: String? {
        permissionArguments.lastIndex(of: Self.agentOption).flatMap { index in
            permissionArguments.indices.contains(index + 1) ? permissionArguments[index + 1] : nil
        }
    }
    
    /// The permission's arguments without the agent they name.
    var agentlessArguments: [String] {
        permissionArguments.enumerated()
            .filter { index, argument in
                argument != Self.agentOption && (index == 0 || permissionArguments[index - 1] != Self.agentOption)
            }
            .map(\.element)
    }
    
    private static let agentOption = "--agent"
    
    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}
