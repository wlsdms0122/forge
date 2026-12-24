//
//  FileLockTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/24/26.
//

import Foundation
import Testing
@testable import Forge

@Suite("FileLock Tests")
struct FileLockTests {
    // MARK: - Property
    private let temporary = TemporaryDirectory("lock")

    // MARK: - Initializer
    // MARK: - Test
    @Test("A file one owner holds is refused to another until the first lets it go")
    func heldFileIsRefusedUntilLetGo() throws {
        // Given
        let file = try temporary.file("forged.lock")
        var sut = try FileLock(at: file)
        #expect(sut != nil)

        // When
        let refused = try FileLock(at: file)
        sut = nil
        let taken = try FileLock(at: file)

        // Then
        #expect(refused == nil)
        #expect(taken != nil)
    }

    @Test("A file that cannot be opened is an error, not a holder")
    func unopenableFileThrows() throws {
        // Given
        let file = try temporary.make().appendingPathComponent("absent/forged.lock")

        // When / Then
        #expect(throws: POSIXError.self) { try FileLock(at: file) }
    }

    // MARK: - Private
}
