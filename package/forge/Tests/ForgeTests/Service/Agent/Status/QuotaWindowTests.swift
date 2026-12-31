//
//  QuotaWindowTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/31/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("QuotaWindow Tests")
struct QuotaWindowTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("known backend window names normalize to duration labels", arguments: [
        ("five_hour", "5h"),
        ("seven_day", "7d"),
        ("weekly", "7d"),
        ("5h", "5h"),
        ("7d", "7d")
    ])
    func knownWindowNamesNormalize(raw: String, expected: String) {
        // Given
        // When
        let normalized = QuotaWindow.normalize(raw)
        
        // Then
        #expect(normalized == expected)
    }
    
    @Test("unmapped window labels stay verbatim", arguments: [
        "seven_day_opus",
        "daily",
        "hourly",
        "monthly",
        "burst"
    ])
    func unmappedWindowNamesStayVerbatim(raw: String) {
        // Given
        // When
        let normalized = QuotaWindow.normalize(raw)
        
        // Then
        #expect(normalized == raw)
    }
    
    @Test("windows sort from shortest duration to longest, followed by unparsed names")
    func windowsSortShortestFirst() {
        // Given
        let unsorted = ["7d", "monthly", "5h", "1d", "30m", "burst"]
        
        // When
        let sorted = unsorted.sorted(by: QuotaWindow.isShorter)
        
        // Then
        #expect(sorted == ["30m", "5h", "1d", "7d", "burst", "monthly"])
    }
    
    // MARK: - Public
    // MARK: - Private
}
