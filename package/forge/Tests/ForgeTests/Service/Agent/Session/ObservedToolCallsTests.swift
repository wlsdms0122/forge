//
//  ObservedToolCallsTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/31/26.
//

@testable import Forge
import Foundation
import Testing
import Warp

@Suite("ObservedToolCalls Tests")
struct ObservedToolCallsTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("records completed, denied, and unended calls in start order with 300-character truncation")
    func recordsCallsInStartOrderAndSettlesUnended() {
        // Given
        let sut = ObservedToolCalls()
        let first = ToolUse(id: "c1", name: "Read", input: ["path": "a.txt"])
        let second = ToolUse(id: "c2", name: "Bash", input: ["command": "ls"], command: "ls")
        let third = ToolUse(id: "c3", name: "Edit", input: ["path": "b.txt"])
        let longOutput = String(repeating: "x", count: 400)
        
        // When
        sut.record(.toolStarted(first))
        sut.record(.toolEnded(first, ToolOutcome(status: .succeeded, output: longOutput)))
        sut.record(.contextAdded(first, "note one"))
        sut.record(.contextAdded(first, "note two"))
        sut.record(.toolStarted(second))
        sut.record(.toolEnded(second, ToolOutcome(status: .denied, output: "blocked")))
        sut.record(.toolStarted(third))
        
        // Then
        let calls = sut.settled()
        #expect(calls.count == 3)
        #expect(calls[0].use == first)
        #expect(calls[0].outcome.status == .succeeded)
        #expect(calls[0].outcome.output.count == 300)
        #expect(calls[0].addedContext == "note one\n\nnote two")
        #expect(calls[1].use == second)
        #expect(calls[1].outcome == ToolOutcome(status: .denied, output: "blocked"))
        #expect(calls[2].use == third)
        #expect(calls[2].outcome == ToolOutcome(status: .failed, output: ToolOutcome.unended))
    }
    
    @Test("reset clears previously recorded calls")
    func resetClearsRecordedCalls() {
        // Given
        let sut = ObservedToolCalls()
        sut.record(.toolStarted(ToolUse(id: "c1", name: "Read", input: .null)))
        
        // When
        sut.reset()
        
        // Then
        #expect(sut.settled().isEmpty)
    }
    
    @Test("BackendUnavailable conforms to Warp.RecoverableFailure as unavailable")
    func backendUnavailableIsCatchableAsUnavailable() {
        // Given
        let error = BackendUnavailable("connection refused")
        
        // When / Then
        #expect(error.type == "unavailable")
        #expect(BackendUnavailable.type == "unavailable")
    }
    
    // MARK: - Public
    // MARK: - Private
}
