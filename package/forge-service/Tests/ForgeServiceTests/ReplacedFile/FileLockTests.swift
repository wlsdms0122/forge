//
//  FileLockTests.swift
//  ForgeServiceTests
//
//  Created by JSilver on 12/30/26.
//

@testable import ForgeService
import Foundation
import Testing
import TestSupport

@Suite("FileLock Tests")
struct FileLockTests {
    // MARK: - Property
    private let directory: TemporaryDirectory
    
    // MARK: - Initializer
    init() throws {
        self.directory = try TemporaryDirectory()
    }
    
    // MARK: - Test
    @Test("a lock is free once its holder is gone, though a copy of the descriptor is open")
    func isFreeBesideACopy() throws {
        // Given
        let path = directory.path("lock")
        var holder: FileLock? = try FileLock(path: path)
        let copy = try #require(copyOfDescriptor(at: path))
        
        defer { close(copy) }
        
        // When
        let held = try FileLock(path: path)
        holder = nil
        let sut = try FileLock(path: path)
        
        // Then
        #expect(holder == nil)
        #expect(held == nil)
        #expect(sut != nil)
    }
    
    // MARK: - Public
    // MARK: - Private
    /// What a child has between being made and running its program.
    private func copyOfDescriptor(at path: String) -> Int32? {
        var file = stat()
        
        guard stat(path, &file) == 0 else { return nil }
        
        return (0..<getdtablesize())
            .first { descriptor in
                var open = stat()
                
                return fstat(descriptor, &open) == 0 && open.st_ino == file.st_ino && open.st_dev == file.st_dev
            }
            .map { descriptor in dup(descriptor) }
    }
}
