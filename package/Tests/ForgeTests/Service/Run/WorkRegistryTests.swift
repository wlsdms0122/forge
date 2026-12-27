//
//  WorkRegistryTests.swift
//  ForgeTests
//
//  Created by JSilver on 8/8/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("WorkRegistry Tests")
struct WorkRegistryTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("Updating the span changes only the span")
    func updateSpanChangesOnlySpan() async {
        // Given
        let registry = WorkRegistry()
        
        // When
        await registerOne(registry, span: "s-root")
        let before = await registry.lookup(runID: "r-test")
        
        // Then
        #expect(before?.nodeID == "s-root")
        await registry.updateSpan(runID: "r-test", nodeID: "s-invoke")
        let record = await registry.lookup(runID: "r-test")
        #expect(record?.nodeID == "s-invoke", "The span should be updated")
        #expect(record?.runID == "r-test")
        #expect(record?.workflowName == "response")
        #expect(record?.principal == "cli:response")
        #expect(record?.rootID == "t-abc")
    }
    
    @Test("Preserves all other fields, including optionals")
    func updateSpanPreservesAllFieldsIncludingOptionals() async {
        // Given
        let registry = WorkRegistry()
        await registry.register(WorkRecord(
            runID: "r-full", workflowName: "wf",
            principal: "cli:wf", origin: .schedule("sched-1"),
            rootID: "root-1", nodeID: "n0",
            correlator: "corr-9", parameters: ["session": .string("s1")]))
        
        // When
        await registry.updateSpan(runID: "r-full", nodeID: "n1")
        let record = await registry.lookup(runID: "r-full")
        
        // Then
        #expect(record?.nodeID == "n1", "Span updated")
        #expect(record?.origin.kind == "schedule", "Origin preserved")
        #expect(record?.origin.id == "sched-1")
        #expect(record?.correlator == "corr-9", "Correlator preserved")
        #expect(record?.parameters?["session"] == .string("s1"), "Parameters preserved")
    }
    
    @Test("Updating the span of an unknown workflow is a no-op")
    func updateSpanUnknownWorkflowIsNoop() async {
        // Given
        let registry = WorkRegistry()
        
        // When
        await registry.updateSpan(runID: "r-missing", nodeID: "s-x")
        let record = await registry.lookup(runID: "r-missing")
        
        // Then
        #expect(record == nil)
    }
    
    @Test("Release removes the record")
    func releaseRemovesRecord() async {
        // Given
        let registry = WorkRegistry()
        
        // When
        await registerOne(registry, span: "s-root")
        await registry.release(runID: "r-test")
        let after = await registry.lookup(runID: "r-test")
        
        // Then
        #expect(after == nil)
    }
    
    @Test("A finished run is not folded into an operator")
    func requireLiveRecordDoesNotFoldStaleIntoOperator() async throws {
        // Given
        let registry = WorkRegistry()
        
        // When
        let operatorRecord = try await registry.requireLiveRecord(runID: nil, context: "t")
        
        // Then
        #expect(operatorRecord == nil)
        await registerOne(registry, span: nil)
        let live = try await registry.requireLiveRecord(runID: "r-test", context: "t")
        #expect(live?.runID == "r-test")
        await registry.release(runID: "r-test")
        do {
            _ = try await registry.requireLiveRecord(runID: "r-test", context: "service.send")
            Issue.record("A stale run-scoped token should be rejected")
        } catch let error as TokenRejected {
            #expect(error.message.contains("finished run"), Comment(rawValue: error.message))
        }
    }
    
    // MARK: - Public
    // MARK: - Private
    private func registerOne(_ registry: WorkRegistry, span: String?) async {
        await registry.register(WorkRecord(
            runID: "r-test", workflowName: "response",
            principal: "cli:response", origin: .rpc,
            rootID: "t-abc", nodeID: span,
            correlator: nil, parameters: nil
        ))
    }
}
