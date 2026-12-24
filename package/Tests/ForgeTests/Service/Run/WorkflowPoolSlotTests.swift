//
//  WorkflowPoolSlotTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/24/26.
//

import Foundation
import Testing
@testable import Forge

@Suite("WorkflowPoolSlot Tests")
struct WorkflowPoolSlotTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("A freed slot goes to the run that has waited longest")
    func slotsAreHandedInOrder() async throws {
        // Given
        let sut = try await makePool(runs: ["holder", "a", "b", "c"])
        let order = OrderedCollector<String>()
        try await sut.acquireStepSlot(runID: "holder")
        var waiters: [Task<Void, any Error>] = []

        for run in ["a", "b", "c"] {
            waiters.append(Task {
                try await sut.acquireStepSlot(runID: run)
                order.append(run)
                await sut.releaseStepSlot(runID: run)
            })
            try await waitUntil { await sut.queuedWaiters == waiters.count }
        }

        // When
        await sut.releaseStepSlot(runID: "holder")

        for waiter in waiters { try await waiter.value }

        // Then
        #expect(order.elements == ["a", "b", "c"])
        #expect(await sut.freeSlots == 1)
    }

    @Test("A waiter that is cancelled leaves the line, and the slot goes to the next")
    func aCancelledWaiterLeavesTheLine() async throws {
        // Given
        let sut = try await makePool(runs: ["holder", "a", "b"])
        try await sut.acquireStepSlot(runID: "holder")
        let first = Task { try await sut.acquireStepSlot(runID: "a") }
        try await waitUntil { await sut.queuedWaiters == 1 }
        let second = Task { try await sut.acquireStepSlot(runID: "b") }
        try await waitUntil { await sut.queuedWaiters == 2 }

        // When
        first.cancel()
        await #expect(throws: CancellationError.self) { try await first.value }
        await sut.releaseStepSlot(runID: "holder")
        try await second.value

        // Then
        #expect(await sut.queuedWaiters == 0)
        #expect(await sut.freeSlots == 0)
        #expect(await sut.snapshot().first { info in info.runID == "b" }?.heldSlots == 1)
    }

    @Test("The active runs are listed in the order they came, with the slots each holds")
    func activeRunsAreListed() async throws {
        // Given
        let pool = try await makePool(runs: ["first", "second"])
        await pool.markStarted(runID: "first")
        try await pool.acquireStepSlot(runID: "first")
        let sut = WorkflowListActiveMethod(pool: pool)

        // When
        let result = try await sut.handle(RPCRequest(id: "a", method: "workflow.list_active", params: [:]))

        // Then
        let runs = try #require(result["runs"]?.arrayValue)
        #expect(runs.map { run in run["run_id"] } == ["first", "second"])
        #expect(runs.map { run in run["state"] } == ["running", "queued"])
        #expect(runs.map { run in run["held_slots"] } == [1, 0])
        #expect(runs.first?["started_at"] != nil)
        #expect(runs.last?["started_at"] == nil)
        #expect(result["maximum_concurrent_steps"] == 1)
        #expect(result["free_slots"] == 0)
        #expect(result["queued_waiters"] == 0)
    }

    // MARK: - Public
    // MARK: - Private
    private func makePool(runs: [String]) async throws -> WorkflowPool {
        let pool = WorkflowPool(maximumConcurrentSteps: 1)

        for run in runs {
            try await pool.register(
                runID: run, workflowName: "wf", rootID: run, origin: .manual, principal: "t")
        }

        return pool
    }

    private func waitUntil(_ condition: () async -> Bool) async throws {
        for _ in 0..<200 {
            if await condition() { return }

            try await Task.sleep(for: .milliseconds(10))
        }

        Issue.record("the condition never held")
    }
}
