//
//  ConformanceTests.swift
//  ForgeConformanceTests
//
//  Created by JSilver on 12/27/26.
//

import Foundation
import Testing

@Suite("Conformance Tests")
struct ConformanceTests {
    // MARK: - Property
    /// One for every case, so it holds how many are asked at once.
    private static let runner = Runner()
    
    // MARK: - Initializer
    // MARK: - Test
    @Test("the instance does as the case says", arguments: try Series.cases())
    func conforms(to sut: Case) async throws {
        // Given
        // When
        let difference = try await Self.runner.difference(from: sut)
        
        // Then
        if let difference {
            Issue.record("\(sut.name): \(difference)\n\(sut.note)")
        }
    }
    
    @Test("a case is a file of its own name, says what it measures and is found by its name alone")
    func casesAreNamed() throws {
        // Given
        // When
        let files = try Series.files()
        let cases = try Series.cases()
        
        // Then. A suite that found nothing would pass by asking nothing
        #expect(!cases.isEmpty)
        #expect(files.map(\.lastPathComponent) == cases.map { sut in sut.name + Case.suffix })
        #expect(Set(cases.map(\.name)).count == cases.count)
        #expect(cases.filter { sut in sut.note.isEmpty }.map(\.name) == [])
    }
    
    // MARK: - Public
    // MARK: - Private
}
