//
//  PermissionTable.swift
//  Forge
//
//  Created by JSilver on 12/24/26.
//

import Foundation

/// What each permission is on the backends of one kind, in the form those take it.
struct PermissionTable<Meaning: Sendable>: Sendable {
    // MARK: - Property
    private let meanings: [String: Meaning]
    private let kind: BackendKind
    
    // MARK: - Initializer
    init(_ meanings: [String: Meaning] = [:], for kind: BackendKind) {
        self.meanings = meanings
        self.kind = kind
    }
    
    // MARK: - Public
    /// What the agent's permission is here, nil for an agent without one.
    func meaning(for agent: Agent) throws -> Meaning? {
        guard let permission = agent.permission else { return nil }
        
        guard let meaning = meanings[permission] else {
            throw AgentValidationError(
                "invoke: permission '\(permission)' says nothing for \(kind.rawValue)"
                    + " (those that do: \(meanings.keys.sorted().joined(separator: ", ")));"
                    + " '\(kind.rawValue)' under [permission.\(permission)] in the daemon's config says it"
            )
        }
        
        return meaning
    }
    
    // MARK: - Private
}
