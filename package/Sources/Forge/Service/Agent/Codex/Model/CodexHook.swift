//
//  CodexHook.swift
//  Forge
//
//  Created by JSilver on 12/24/26.
//

import Foundation

/// A hook as codex's `hooks/list` tells of it.
struct CodexHook: Sendable, Equatable, Decodable {
    // MARK: - Property
    /// The name codex keeps the hook's trust under.
    let key: String
    let eventName: String
    let command: String?
    let currentHash: String
    let trustStatus: String
    let enabled: Bool
    
    /// Codex runs the hook.
    var isRun: Bool { enabled && trustStatus == "trusted" }
    
    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}
