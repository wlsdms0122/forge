//
//  HookCommandTests.swift
//  ForgeCLITests
//
//  Created by JSilver on 12/31/26.
//

@testable import ForgeCLI
import Foundation
import Testing

@Suite("HookCommand Tests")
struct HookCommandTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("forge hook is hidden from forge help while forge hook --help remains available")
    func hookCommandIsHiddenFromTopLevelHelp() {
        // Given
        let sut = HookCommand.self
        
        // When
        let topLevelHelp = ForgeCommand.helpMessage()
        let hookHelp = sut.helpMessage()
        
        // Then
        #expect(sut.configuration.shouldDisplay == false)
        #expect(!topLevelHelp.contains("forge hook"))
        #expect(!topLevelHelp.contains("\n  hook"))
        #expect(hookHelp.contains("FORGE_HOOK"))
    }
    
    // MARK: - Public
    // MARK: - Private
}
