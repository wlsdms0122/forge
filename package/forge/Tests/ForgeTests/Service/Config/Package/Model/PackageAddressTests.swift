//
//  PackageAddressTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/30/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("PackageAddress Tests")
struct PackageAddressTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("a colon in the first part of a relative path names a package", arguments: [
        ("tool:a/b.yaml", "tool", "a/b.yaml"),
        ("tool:a:b.yaml", "tool", "a:b.yaml"),
        (":a.yaml", "", "a.yaml"),
        ("tool:", "tool", "")
    ])
    func colonInTheFirstPart(path: String, name: String, rest: String) throws {
        // Given
        // When
        let sut = try #require(PackageAddress(path))
        
        // Then
        #expect(sut.name == name)
        #expect(sut.path == rest)
    }
    
    @Test("any other path is no address", arguments: ["a/b.yaml", "a/b:c.yaml", "/tool:a.yaml", "<inline>", ""])
    func anyOtherPath(path: String) {
        // Given
        // When
        let sut = PackageAddress(path)
        
        // Then
        #expect(sut == nil)
    }
    
    @Test("a relative path without a name is the package's, and any other is as it is written", arguments: [
        ("a/b.yaml", "tool:a/b.yaml"),
        (".", "tool:."),
        ("a/b:c.yaml", "tool:a/b:c.yaml"),
        ("other:a.yaml", "other:a.yaml"),
        ("/a.yaml", "/a.yaml"),
        ("", "")
    ])
    func nameOfAPathItWrites(path: String, whole: String) throws {
        // Given
        let sut = try #require(PackageAddress("tool:main.yaml"))
        
        // When
        // Then
        #expect(sut.naming(path) == whole)
    }
    
    // MARK: - Public
    // MARK: - Private
}
