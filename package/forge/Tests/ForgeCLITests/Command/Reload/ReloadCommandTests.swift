//
//  ReloadCommandTests.swift
//  ForgeCLITests
//
//  Created by JSilver on 12/25/26.
//

@testable import Forge
@testable import ForgeCLI
import Testing

@Suite("ReloadCommand Tests")
struct ReloadCommandTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("The answer prints each part that holds something under its title")
    func printsThePartsThatHoldSomething() {
        // Given
        let result: JSONValue = [
            "applied": ["service.slack", "session.context_limit"],
            "restart": ["session.retention_days"],
            "skipped": [["table": "provider.local", "reason": "'kind' is required"]],
            "services": ["added": ["slack"], "removed": [], "changed": ["a", "b"]],
            "schedules": ["added": [], "removed": ["morning"], "changed": []]
        ]
        
        // When
        let sut = ReloadCommand.text(of: result)
        
        // Then
        #expect(
            sut == """
                applied:
                  service.slack
                  session.context_limit
                waiting for a restart:
                  session.retention_days
                skipped:
                  provider.local: 'kind' is required
                services:
                  added: slack
                  changed: a, b
                schedules:
                  removed: morning
                """
        )
    }
    
    @Test("An answer that holds nothing says so")
    func saysThatNothingChanged() {
        // Given
        let result: JSONValue = [
            "applied": [],
            "restart": [],
            "skipped": [],
            "services": ["added": [], "removed": [], "changed": []]
        ]
        
        // When
        let sut = ReloadCommand.text(of: result)
        
        // Then
        #expect(sut == "nothing changed")
    }
    
    // MARK: - Public
    // MARK: - Private
}
