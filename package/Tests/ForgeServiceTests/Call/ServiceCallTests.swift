//
//  ServiceCallTests.swift
//  ForgeServiceTests
//
//  Created by JSilver on 12/25/26.
//

@testable import ForgeService
import Foundation
import Testing

@Suite("ServiceCall Tests")
struct ServiceCallTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("a payload is handed over in ASCII, and reads as the same text", arguments: [
        "한글",
        "é \u{65}\u{301}",
        "👩‍💻",
        "a\"b\\c\nd"
    ])
    func argumentIsASCII(text: String) throws {
        // Given
        let sut = ServiceCall(to: "inbox")
        
        // When
        let argument = try sut.argument(from: ["text": text])
        
        // Then
        let read = try JSONDecoder().decode([String: String].self, from: Data(argument.utf8))
        #expect(argument.utf8.count == argument.unicodeScalars.count)
        #expect(read["text"].map { text in Array(text.unicodeScalars) } == Array(text.unicodeScalars))
    }
    
    // MARK: - Public
    // MARK: - Private
}
