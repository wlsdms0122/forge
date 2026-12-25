//
//  ScriptedBackend.swift
//  ForgeTests
//
//  Created by JSilver on 12/25/26.
//

@testable import Forge
import Foundation

/// A backend whose turn is what `turn` does with it, and whose answer is the text that returns.
struct ScriptedBackend: Backend {
    // MARK: - Property
    private let turn: @Sendable (AgentInvocation) async throws -> String
    
    // MARK: - Initializer
    init(_ turn: @escaping @Sendable (AgentInvocation) async throws -> String) {
        self.turn = turn
    }
    
    // MARK: - Public
    func invoke(_ invocation: AgentInvocation) async throws -> BackendResponse {
        BackendResponse(text: try await turn(invocation))
    }
    
    // MARK: - Private
}
