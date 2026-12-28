//
//  ForgeExecutableTests.swift
//  ForgeServiceTests
//
//  Created by JSilver on 12/28/26.
//

@testable import ForgeService
import Foundation
import Testing

@Suite("Forge Executable Tests")
struct ForgeExecutableTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Lifecycle
    // MARK: - Test
    @Test("a path is taken from the folder of the process, and may lead up")
    func startsByARelativePath() throws {
        // Given
        let up = FileManager.default.currentDirectoryPath.split(separator: "/").map { _ in ".." }.joined(separator: "/")
        let sut = ForgeExecutable(environment: ["FORGE_BIN": "\(up)/usr/bin/true"])
        
        // When
        let process = sut.process([])
        try process.run()
        process.waitUntilExit()
        
        // Then
        #expect(process.terminationStatus == 0)
    }
    
    // MARK: - Public
    // MARK: - Private
}
