//
//  YAMLSpecTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/31/26.
//

import Foundation
import Testing
@testable import Forge

@Suite("YAMLSpec Tests")
struct YAMLSpecTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("A text that is no YAML is refused with the line it stopped at and the one that began it", arguments: [
        ("a: 1\nb: [c\nd: 2\n", "line 3, column 2: ", " in line 2, column 4: "),
        ("a: 1\nb 2\nc: 3\n", "line 3, column 1: ", " in line 2, column 1: "),
        ("a: 1\nb: \"c\nd: 3\n", "line 4, column 1: ", " in line 2, column 4: "),
        ("a: 1\n b: 2\n", "line 2, column 3: ", ""),
        ("a: 1\nb: 2\na: 3\n", "line 3, column 1: ", "the key 'a' is written more than once"),
        ("a: 1\nb: \u{1}\n", "2:4: ", "")
    ])
    func refusesWithThePlace(text: String, stop: String, beginning: String) throws {
        // When
        let error = #expect(throws: DecodingError.self) {
            try YAMLSpec.decode([String: Int].self, from: Data(text.utf8))
        }
        
        // Then
        let reason = try #require(error?.reason)
        #expect(reason.hasPrefix("not valid YAML: \(stop)"), "\(reason)")
        #expect(beginning.isEmpty || reason.contains(beginning), "\(reason)")
        #expect(!reason.contains("\n"), "\(reason)")
    }
    
    // MARK: - Public
    // MARK: - Private
}
