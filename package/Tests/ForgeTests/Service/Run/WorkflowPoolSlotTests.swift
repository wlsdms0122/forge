//
//  WorkflowPoolSlotTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/24/26.
//

@testable import Forge
import Foundation
import Testing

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
    
    @Test("Steps that wait start in the order they came as the maximum goes up, as many as it frees")
    func raisedMaximumStartsTheLineInOrder() async throws {
        // Given
        let sut = try await makePool(runs: ["holder", "a", "b", "c", "d"])
        try await sut.acquireStepSlot(runID: "holder")
        _ = try await line(["a", "b", "c", "d"], in: sut)
        
        // When
        await sut.resize(maximumConcurrentSteps: 3, maximumActiveRuns: 256)
        
        // Then
        try await waitUntil { await holders(of: sut) == ["holder", "a", "b"] }
        #expect(await sut.queuedWaiters == 2)
        #expect(await sut.freeSlots == 0)
        #expect(await sut.configuredSlots == 3)
        
        await sut.resize(maximumConcurrentSteps: 9, maximumActiveRuns: 256)
        
        try await waitUntil { await holders(of: sut) == ["holder", "a", "b", "c", "d"] }
        #expect(await sut.freeSlots == 4)
    }
    
    @Test("A maximum lowered under the steps that run takes no slot from them, and a new step waits its turn")
    func loweredMaximumLeavesWhatRuns() async throws {
        // Given
        let sut = try await makePool(runs: ["a", "b", "c", "late"], maximumConcurrentSteps: 3)
        
        for run in ["a", "b", "c"] { try await sut.acquireStepSlot(runID: run) }
        
        // When
        await sut.resize(maximumConcurrentSteps: 1, maximumActiveRuns: 256)
        
        // Then
        #expect(await holders(of: sut) == ["a", "b", "c"])
        #expect(await sut.freeSlots == 0)
        #expect(await sut.health().slotsFree == 0)
        #expect(await sut.health().slotsMax == 1)
        
        _ = try await line(["late"], in: sut)
        
        await sut.releaseStepSlot(runID: "a")
        await sut.releaseStepSlot(runID: "b")
        
        #expect(await sut.queuedWaiters == 1, "the one slot left is still held")
        #expect(await sut.freeSlots == 0)
        
        await sut.releaseStepSlot(runID: "c")
        
        try await waitUntil { await holders(of: sut) == ["late"] }
        #expect(await sut.freeSlots == 0)
    }
    
    @Test("A maximum lowered and raised again frees what it would have had it never moved")
    func maximumRaisedAgainCountsWhatIsHeld() async throws {
        // Given
        let sut = try await makePool(runs: ["a", "b", "c", "late"], maximumConcurrentSteps: 3)
        
        for run in ["a", "b", "c"] { try await sut.acquireStepSlot(runID: run) }
        
        // When
        await sut.resize(maximumConcurrentSteps: 1, maximumActiveRuns: 256)
        await sut.releaseStepSlot(runID: "a")
        _ = try await line(["late"], in: sut)
        await sut.resize(maximumConcurrentSteps: 4, maximumActiveRuns: 256)
        
        // Then
        try await waitUntil { await holders(of: sut) == ["b", "c", "late"] }
        #expect(await sut.freeSlots == 1)
        
        for run in ["b", "c", "late"] { await sut.releaseStepSlot(runID: run) }
        
        #expect(await sut.freeSlots == 4)
    }
    
    @Test("Slots a raised maximum frees pass over the waiters that were cancelled")
    func raisedMaximumPassesOverTheCancelled() async throws {
        // Given
        let sut = try await makePool(runs: ["holder", "a", "b", "c", "d"])
        try await sut.acquireStepSlot(runID: "holder")
        let waiters = try await line(["a", "b", "c", "d"], in: sut)
        
        // When
        await sut.cancel(runID: "a")
        waiters[2].cancel()
        await #expect(throws: CancellationError.self) { try await waiters[0].value }
        await #expect(throws: CancellationError.self) { try await waiters[2].value }
        await sut.resize(maximumConcurrentSteps: 3, maximumActiveRuns: 256)
        
        // Then
        try await waitUntil { await holders(of: sut) == ["holder", "b", "d"] }
        #expect(await sut.queuedWaiters == 0)
        #expect(await sut.freeSlots == 0)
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
    
    @Test("Runs are listed in the order they came, though the wall clock steps back")
    func wallClockThatStepsBackKeepsTheOrder() async throws {
        // Given
        let sut = WorkflowPool(maximumConcurrentSteps: 1)
        
        for (run, seconds) in [("first", 30.0), ("second", 20.0), ("third", 10.0)] {
            try await sut.register(
                runID: run, workflowName: "wf", rootID: run, parentRunID: nil, origin: .manual, principal: "t",
                mode: .awaited, at: Date(timeIntervalSince1970: seconds))
        }
        
        // When
        let listed = await sut.snapshot().map(\.runID)
        
        // Then
        #expect(listed == ["first", "second", "third"])
    }
    
    // MARK: - Public
    // MARK: - Private
    private func makePool(runs: [String], maximumConcurrentSteps: Int = 1) async throws -> WorkflowPool {
        let pool = WorkflowPool(maximumConcurrentSteps: maximumConcurrentSteps)
        
        for run in runs {
            try await pool.register(
                runID: run, workflowName: "wf", rootID: run, origin: .manual, principal: "t")
        }
        
        return pool
    }
    
    /// The runs' steps waiting for a slot, in the line in this order.
    private func line(_ runs: [String], in pool: WorkflowPool) async throws -> [Task<Void, any Error>] {
        var waiters: [Task<Void, any Error>] = []
        
        for run in runs {
            waiters.append(Task { try await pool.acquireStepSlot(runID: run) })
            try await waitUntil { await pool.queuedWaiters == waiters.count }
        }
        
        return waiters
    }
    
    private func holders(of pool: WorkflowPool) async -> [String] {
        await pool.snapshot().filter { info in info.heldSlots > 0 }.map(\.runID)
    }
    
    private func waitUntil(_ condition: () async -> Bool) async throws {
        for _ in 0..<200 {
            if await condition() { return }
            
            try await Task.sleep(for: .milliseconds(10))
        }
        
        Issue.record("the condition never held")
    }
}
