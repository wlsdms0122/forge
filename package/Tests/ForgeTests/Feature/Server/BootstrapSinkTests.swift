//
//  BootstrapSinkTests.swift
//  ForgeTests
//
//  Created by JSilver on 8/8/26.
//

@testable import Forge
import Testing

@Suite("BootstrapSink Tests")
struct BootstrapSinkTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("a valid bootstrap fd takes precedence")
    func validFdTakesPrecedence() {
        // Given
        
        // When
        
        // Then
        #expect(Server.bootstrapSink(descriptor: "3", isTTY: false) == .fd(3))
        #expect(Server.bootstrapSink(descriptor: "3", isTTY: true) == .fd(3))
        #expect(Server.bootstrapSink(descriptor: "7", isTTY: false) == .fd(7))
    }
    
    @Test("without an fd, interactive sessions go to stdout")
    func noFdInteractiveGoesStdout() {
        // Given
        
        // When
        
        // Then
        #expect(Server.bootstrapSink(descriptor: nil, isTTY: true) == .stdout)
    }
    
    @Test("with neither fd nor TTY, nothing is emitted anywhere")
    func noFdNonTTYWithheld() {
        // Given
        
        // When
        
        // Then
        #expect(Server.bootstrapSink(descriptor: nil, isTTY: false) == .withheld)
    }
    
    @Test("an invalid fd falls back without leaking to stdout")
    func invalidFdFallsBackNotStdoutLeak() {
        // Given
        
        // When
        
        // Then
        #expect(Server.bootstrapSink(descriptor: "abc", isTTY: false) == .withheld)
        #expect(Server.bootstrapSink(descriptor: "-1", isTTY: false) == .withheld)
        #expect(Server.bootstrapSink(descriptor: "", isTTY: false) == .withheld)
        #expect(Server.bootstrapSink(descriptor: "abc", isTTY: true) == .stdout)
    }
    
    // MARK: - Public
    // MARK: - Private
}
