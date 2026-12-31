//
//  BackendConfiguration.swift
//  Forge
//
//  Created by JSilver on 10/30/26.
//

import Foundation

enum BackendConfiguration: Sendable, Equatable {
    case claude(executable: String)
    case codex(executable: String)
    case antigravity(executable: String)
    case openAICompatible(endpoint: URL, apiKey: String?)
    
    // MARK: - Property
    var kind: BackendKind {
        switch self {
        case .claude:
            return .claude
        
        case .codex:
            return .codex
        
        case .antigravity:
            return .antigravity
        
        case .openAICompatible:
            return .openAICompatible
        }
    }
    
    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}
