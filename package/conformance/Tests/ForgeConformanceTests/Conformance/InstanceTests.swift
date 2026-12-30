//
//  InstanceTests.swift
//  ForgeConformanceTests
//
//  Created by JSilver on 12/30/26.
//

import Foundation
import Testing

@Suite("Instance Tests")
struct InstanceTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("a daemon that does not begin in time is ended by the instance that started it")
    func lateDaemonIsEnded() throws {
        // Given
        let sut = try Instance(Setting(["stopped": "true"]), patience: 0)
        
        defer { sut.tearDown() }
        
        // When
        #expect(throws: ConformanceError.self) { try sut.restart(killed: false) }
        
        // Then
        #expect(sut.daemon?.isRunning != true)
    }
    
    // MARK: - Public
    // MARK: - Private
}
