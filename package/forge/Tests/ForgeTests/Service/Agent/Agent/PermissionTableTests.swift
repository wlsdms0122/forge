//
//  PermissionTableTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/24/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("PermissionTable Tests")
struct PermissionTableTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("an agent's permission is what the table holds under its name")
    func namedPermissionIsItsMeaning() throws {
        // Given
        let sut = PermissionTable(["read": 1, "write": 2], for: .claudeCLI)
        
        // When
        let meaning = try sut.meaning(for: Agent(model: nil, permission: "write"))
        
        // Then
        #expect(meaning == 2)
    }
    
    @Test("an agent without a permission has no meaning, and is not refused")
    func noPermissionIsNoMeaning() throws {
        // Given
        let sut = PermissionTable(["read": 1], for: .claudeCLI)
        
        // When
        let meaning = try sut.meaning(for: Agent(model: nil))
        
        // Then
        #expect(meaning == nil)
    }
    
    @Test("a name the table does not hold is refused, with the kind and the names that say something for it")
    func unsaidNameIsRefused() throws {
        // Given
        let sut = PermissionTable(["write": 2, "read": 1], for: .codexCLI)
        
        // When
        let refusal = try #require(throws: AgentValidationError.self) {
            try sut.meaning(for: Agent(model: nil, permission: "review"))
        }
        
        // Then
        #expect(refusal.message.contains("permission 'review' says nothing for codex-cli"), "\(refusal.message)")
        #expect(refusal.message.contains("(those that do: read, write)"), "\(refusal.message)")
    }
    
    // MARK: - Public
    // MARK: - Private
}
