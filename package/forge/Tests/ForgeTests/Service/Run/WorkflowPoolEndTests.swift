//
//  WorkflowPoolEndTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/26/26.
//

@testable import Forge
import Testing

@Suite("WorkflowPoolEnd Tests")
struct WorkflowPoolEndTests {
    // MARK: - Property
    private let sut = WorkflowPool(maximumConcurrentSteps: 1, maximumActiveRuns: 2)
    
    // MARK: - Initializer
    // MARK: - Test
    @Test("A run that returned is kept as ended and ok, and counts as active no more")
    func returnedRunIsKept() async throws {
        // Given
        try await sut.register("r1")
        await sut.markStarted(runID: "r1")
        
        // When
        await sut.unregister(runID: "r1", durationMs: 42, failure: nil)
        
        // Then
        let fields = try #require(await sut.run("r1")).fields
        #expect(fields["state"] == "ended")
        #expect(fields["status"] == "ok")
        #expect(fields["duration_ms"] == 42)
        #expect(fields["started_at"] != nil)
        #expect(fields["ended_at"] != nil)
        #expect(fields["error"] == nil)
        #expect(await sut.snapshot().isEmpty)
        #expect(await sut.health().activeRuns == 0)
        #expect(await sut.drain(graceSeconds: 0).isEmpty)
    }
    
    @Test("A run that failed keeps the type and the first 300 characters of the message, and nothing else of the error")
    func failedRunKeepsItsReason() async throws {
        // Given
        try await sut.register("r1")
        let failure = ErrorObject(
            type: "BackendNonzeroExit",
            message: String(repeating: "x", count: 1_000),
            details: ["stderr": "long"]
        )
        
        // When
        await sut.unregister(runID: "r1", durationMs: 1, failure: failure)
        
        // Then
        let fields = try #require(await sut.run("r1")).fields
        #expect(fields["status"] == "failed")
        #expect(fields["error"] == [
            "type": "BackendNonzeroExit",
            "message": .string(String(repeating: "x", count: 300))
        ])
    }
    
    @Test("A run cancelled before its body starts still has its start, and stays cancelling through it")
    func cancelledRunHasItsStart() async throws {
        // Given
        try await sut.register("r1")
        await sut.cancel(runID: "r1")
        
        // When
        await sut.markStarted(runID: "r1")
        
        // Then
        let started = try #require(await sut.run("r1"))
        #expect(started.fields["state"] == "cancelling")
        #expect(started.fields["started_at"] != nil)
        
        await sut.unregister(runID: "r1")
        #expect(await sut.run("r1")?.fields["started_at"] == started.fields["started_at"])
    }
    
    @Test("The last 1,024 runs that ended are kept, and the one before them is forgotten")
    func lastEndedRunsAreKept() async throws {
        // Given / When
        for index in 0...1_024 {
            try await sut.register("r\(index)")
            await sut.unregister(runID: "r\(index)")
        }
        
        // Then
        #expect(await sut.run("r0") == nil)
        #expect(await sut.run("r1") != nil)
        #expect(await sut.run("r1024") != nil)
    }
    
    @Test("A run stays below the ones above it after the run between them is forgotten")
    func lineOutlivesTheRunBetween() async throws {
        // Given
        let sut = WorkflowPool(maximumConcurrentSteps: 1)
        try await sut.register("top")
        try await sut.register("between", under: "top")
        try await sut.register("below", under: "between", mode: .unawaited)
        await sut.unregister(runID: "between")
        
        // When
        for index in 0..<1_024 {
            try await sut.register("r\(index)")
            await sut.unregister(runID: "r\(index)")
        }
        
        // Then
        let below = try #require(await sut.run("below"))
        #expect(await sut.run("between") == nil)
        #expect(below.isWithin("below"))
        #expect(below.isWithin("between"))
        #expect(below.isWithin("top"))
        #expect(!below.isWithin("r1"))
    }
    
    @Test("A chain of runs that each start the next holds no more ancestors than the pool knows runs")
    func endlessChainStaysBounded() async throws {
        // Given
        try await sut.register("r0")
        
        // When
        for index in 1...3_000 {
            try await sut.register("r\(index)", under: "r\(index - 1)", mode: .unawaited)
            await sut.unregister(runID: "r\(index - 1)")
        }
        
        // Then
        let last = try #require(await sut.run("r3000"))
        #expect(last.ancestors.count <= 1_026)
        #expect(last.ancestors.last == "r2999")
    }
    
    // MARK: - Public
    // MARK: - Private
}
