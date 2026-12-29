//
//  ToolCallTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/1/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("ToolCall Tests")
struct ToolCallTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("a turn's record of a call reads as the call and how it ended")
    func recordReadsAsTheCallAndItsOutcome() {
        // Given
        var event = ToolEvent(
            id: "c1",
            name: "Bash",
            input: #"{"command":"ls"}"#,
            result: "refused",
            isError: true,
            command: "ls"
        )
        
        event.isDenied = true
        
        // When
        let sut = ToolCall(event)
        
        // Then
        #expect(
            sut.use == ToolUse(
                id: "c1",
                name: "Bash",
                input: ["command": "ls"],
                command: "ls"
            )
        )
        #expect(sut.outcome == ToolOutcome(status: .denied, output: "refused"))
    }
    
    @Test("an output and an added context past 300 characters are cut there")
    func longTextsAreCut() {
        // Given
        var event = ToolEvent(id: "c1", name: "tool", result: String(repeating: "a", count: 301))
        
        event.addedContext = String(repeating: "b", count: 301)
        
        // When
        let sut = ToolCall(event)
        
        // Then
        #expect(sut.outcome.output == String(repeating: "a", count: 300))
        #expect(sut.addedContext == String(repeating: "b", count: 300))
    }
    
    @Test("an input that is not JSON is kept as its text")
    func inputThatIsNotJSONIsKeptAsText() {
        // Given
        
        // When
        let sut = ToolCall(ToolEvent(id: "c1", name: "tool", input: "plain"))
        
        // Then
        #expect(sut.use.input == .string("plain"))
    }
    
    // MARK: - Public
    // MARK: - Private
}
