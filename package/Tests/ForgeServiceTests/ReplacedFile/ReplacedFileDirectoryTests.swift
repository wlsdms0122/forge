//
//  ReplacedFileDirectoryTests.swift
//  ForgeServiceTests
//
//  Created by JSilver on 12/28/26.
//

@testable import ForgeService
import Foundation
import Testing
import TestSupport

@Suite("ReplacedFileDirectory Tests")
struct ReplacedFileDirectoryTests {
    // MARK: - Property
    private let directory: TemporaryDirectory
    
    // MARK: - Initializer
    init() throws {
        self.directory = try TemporaryDirectory()
    }
    
    // MARK: - Lifecycle
    // MARK: - Test
    @Test("what is written is read by its name until it is removed, and a file that does not read is named")
    func readsWhatIsWritten() throws {
        // Given
        let sut = try ReplacedFileDirectory<[Int]>(path: directory.path("values"), name: "value")
        try "no".write(toFile: directory.path("values/broken.json"), atomically: true, encoding: .utf8)
        try "no".write(toFile: directory.path("values/other.txt"), atomically: true, encoding: .utf8)
        
        // When
        try sut.write([1], as: "a.b")
        try sut.write([2], as: "a.b")
        try sut.write([3], as: "c")
        let both = try sut.read()
        try sut.remove("c")
        let one = try sut.read()
        
        // Then
        #expect(both.values == ["a.b": [2], "c": [3]])
        #expect(both.unreadable == ["broken"])
        #expect(one.values == ["a.b": [2]])
    }
    
    @Test("the longest name a file can have is written again and again")
    func longestName() throws {
        // Given
        let sut = try ReplacedFileDirectory<[Int]>(path: directory.path("values"), name: "value")
        let name = String(repeating: "a", count: Int(NAME_MAX) - ".json".count)
        
        // When
        try sut.write([1], as: name)
        try sut.write([2], as: name)
        
        // Then
        #expect(try sut.read().values == [name: [2]])
    }
    
    @Test("a date is read as the one that was written, and one to the second reads as well", arguments: [
        -0.25, 0, 0.1, 820_000_000.123_456_7, 820_000_000.999_999_9
    ])
    func dateIsWhole(interval: Double) throws {
        // Given
        let sut = try ReplacedFileDirectory<[Date]>(path: directory.path("values"), name: "value")
        let date = Date(timeIntervalSinceReferenceDate: interval)
        let path = directory.path("values/b.json")
        try #"["2026-12-25T14:10:03Z"]"#.write(toFile: path, atomically: true, encoding: .utf8)
        
        // When
        try sut.write([date], as: "a")
        
        // Then
        #expect(try sut.read().values == ["a": [date], "b": [Date(timeIntervalSince1970: 1_798_207_803)]])
    }
    
    @Test("a directory is one holder's")
    func oneHolder() throws {
        // Given
        let path = directory.path("values")
        let sut = try ReplacedFileDirectory<[Int]>(path: path, name: "value")
        
        // When
        let result = Result { try ReplacedFileDirectory<[Int]>(path: path, name: "value") }
        
        // Then
        #expect(throws: ReplacedFileError.held(name: "value", path: path)) { try result.get() }
        withExtendedLifetime(sut) {}
    }
    
    // MARK: - Public
    // MARK: - Private
}
