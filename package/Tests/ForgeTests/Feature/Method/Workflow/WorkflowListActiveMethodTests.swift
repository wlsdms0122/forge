//
//  WorkflowListActiveMethodTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/26/26.
//

@testable import Forge
import Testing

@Suite("WorkflowListActiveMethod Tests")
struct WorkflowListActiveMethodTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("A row says the root, the parent and whether the run is awaited, and an ended run has none")
    func rowPlacesTheRunInItsTree() async throws {
        // Given
        let pool = WorkflowPool(maximumConcurrentSteps: 1)
        let sut = WorkflowListActiveMethod(pool: pool)
        try await pool.register("top")
        try await pool.register("child", under: "top")
        try await pool.register("job", under: "child", mode: .unawaited)
        try await pool.register("over")
        await pool.unregister(runID: "over")
        await pool.markStarted(runID: "top")
        
        // When
        let result = try await sut.handle(RPCRequest(id: "1", method: "workflow.list_active", params: [:]))
        
        // Then
        let rows = try #require(result["runs"]?.arrayValue)
        #expect(rows.map { row in row["run_id"] } == ["top", "child", "job"])
        #expect(rows.map { row in row["root_id"] } == ["top", "top", "top"])
        #expect(rows.map { row in row["parent_run_id"] } == [nil, "top", "child"])
        #expect(rows.map { row in row["async"] } == [false, false, true])
        #expect(rows[0].objectValue.map { row in Set(row.keys) } == [
            "run_id", "workflow_name", "state", "origin", "principal", "root_id", "async", "enqueued_at",
            "started_at", "held_slots"
        ])
    }
    
    // MARK: - Public
    // MARK: - Private
}
