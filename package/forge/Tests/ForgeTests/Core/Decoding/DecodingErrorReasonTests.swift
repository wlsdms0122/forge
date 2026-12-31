//
//  DecodingErrorReasonTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/31/26.
//

import Foundation
import Testing
@testable import Forge

@Suite("DecodingError reason Tests")
struct DecodingErrorReasonTests {
    private struct Order: Decodable {
        // MARK: - Property
        let name: String
        let count: Int?
        let isPaid: Bool?
        let lines: [Line]?
        let every: Interval?
        
        // MARK: - Initializer
        // MARK: - Public
        // MARK: - Private
    }
    
    private struct Line: Decodable {
        // MARK: - Property
        let item: String
        
        // MARK: - Initializer
        // MARK: - Public
        // MARK: - Private
    }
    
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("It says at which key something is missing or wrong, in one line", arguments: [
        (#"{}"#, "'name' required"),
        (#"{"name": 1}"#, "'name' must be a string"),
        (#"{"name": null}"#, "'name' must be a string"),
        (#"{"name": "a", "count": "b"}"#, "'count' must be a number"),
        (#"{"name": "a", "isPaid": "b"}"#, "'isPaid' must be a boolean"),
        (#"{"name": "a", "lines": {}}"#, "'lines' must be an array"),
        (#"{"name": "a", "lines": ["b"]}"#, "'lines[0]' must be an object"),
        (#"{"name": "a", "lines": [{"item": "b"}, {}]}"#, "'lines[1].item' required"),
        (#"{"name": "a", "every": "1x"}"#, "'every': unsupported duration unit 'x' in: 1x"),
        (#"[]"#, "the top level must be an object")
    ])
    func saysWhereAndWhat(json: String, reason: String) {
        // When
        let sut = #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(Order.self, from: Data(json.utf8))
        }
        
        // Then
        #expect(sut?.reason == reason)
    }
    
    @Test("What was wrong at no key is told as it is")
    func saysWhatIsWrongAtNoKey() {
        // Given
        let sut = DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "empty YAML document"))
        
        // Then
        #expect(sut.reason == "empty YAML document")
    }
    
    // MARK: - Public
    // MARK: - Private
}
