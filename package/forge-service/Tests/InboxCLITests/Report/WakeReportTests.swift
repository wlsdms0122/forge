//
//  WakeReportTests.swift
//  InboxCLITests
//
//  Created by JSilver on 12/31/26.
//

@testable import InboxCLI
import Testing

@Suite("WakeReport Tests")
struct WakeReportTests {
    // MARK: - Property
    private let result = WakeResult(
        woken: ["ember", "ember/home"],
        left: [
            UnwokenGroup(group: "other/one", reason: "not theirs to know"),
            UnwokenGroup(group: "none", reason: "there is\u{1b}[2J no agent")
        ]
    )
    
    // MARK: - Initializer
    // MARK: - Lifecycle
    // MARK: - Test
    @Test("where the group was not woken it says why and how to try again, and nothing can repaint the line")
    func tellsWhyAndWhatToDo() {
        // Given
        let sut = WakeReport(result, group: "none")
        
        // When
        let text = sut.text
        
        // Then
        #expect(text == """
            The answer is kept, but none is not woken yet: there is\\u{1b}[2J no agent
            To try again: forge workflow dispatch inbox:wake.yaml
            """)
    }
    
    @Test("where the group was woken, or read the answer before, there is nothing to say", arguments: [
        "ember",
        "ember/home",
        "night"
    ])
    func saysNothingWhereThereIsNothingToDo(group: String) {
        // Given
        let sut = WakeReport(result, group: group)
        
        // When
        let text = sut.text
        
        // Then
        #expect(text == nil)
    }
    
    // MARK: - Public
    // MARK: - Private
}
