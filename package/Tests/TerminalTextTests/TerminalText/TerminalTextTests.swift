//
//  TerminalTextTests.swift
//  TerminalTextTests
//
//  Created by JSilver on 12/26/26.
//

import TerminalText
import Testing

@Suite("TerminalText Tests")
struct TerminalTextTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("a character that would move the cursor or turn the text around is shown as its number", arguments: [
        ("\u{1b}[2K", "\\u{1b}[2K"),
        ("a\u{8}b\rc", "a\\u{8}b\\u{d}c"),
        ("\u{202e}sl", "\\u{202e}sl"),
        ("한글\tcafé 👩‍💻", "한글\tcafé 👩‍💻")
    ])
    func controlsAreShown(text: String, expected: String) {
        // Given
        let sut = TerminalText(text)
        
        // When
        let shown = sut.description
        
        // Then
        #expect(shown == expected)
    }
    
    // MARK: - Public
    // MARK: - Private
}
