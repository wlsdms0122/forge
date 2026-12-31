//
//  StateFolder.swift
//  ForgeService
//
//  Created by JSilver on 12/31/26.
//

import Foundation

/// The folder a daemon gives to what it starts, to keep there what outlives it.
public struct StateFolder {
    // MARK: - Property
    private let path: String
    
    // MARK: - Initializer
    /// Nil where the environment names none, as outside of a daemon.
    public init?(environment: [String: String] = ProcessInfo.processInfo.environment) {
        guard let path = environment["FORGE_STATE"], !path.isEmpty else { return nil }
        
        self.path = path
    }
    
    // MARK: - Public
    public func path(of name: String) -> String {
        "\(path)/\(name)"
    }
    
    // MARK: - Private
}
