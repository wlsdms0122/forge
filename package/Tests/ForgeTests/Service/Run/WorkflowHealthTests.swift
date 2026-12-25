//
//  WorkflowHealthTests.swift
//  ForgeTests
//
//  Created by JSilver on 8/8/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("WorkflowHealth Tests")
struct WorkflowHealthTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("Refuses at the cap and reports which tree is full")
    func registerRefusesAtCapWithTreeDiagnostics() async throws {
        // Given
        let pool = WorkflowPool(maximumConcurrentSteps: 1, maximumActiveRuns: 2)
        try await pool.register(runID: "r1", workflowName: "loop", rootID: "root-A",
            origin: .manual, principal: "t")
        try await pool.register(runID: "r2", workflowName: "loop", rootID: "root-A",
            origin: .manual, principal: "t")
        
        // When
        do {
            try await pool.register(runID: "r3", workflowName: "loop", rootID: "root-A",
                origin: .manual, principal: "t")
            
            // Then
            Issue.record("Should be refused when the cap is reached")
        } catch {
            let message = "\(error)"
            #expect(message.contains("active run cap (2)"), Comment(rawValue: message))
            #expect(message.contains("root-A=2"), Comment(rawValue: message))
        }
        
        let health = await pool.health()
        #expect(health.refusedRuns == 1)
        #expect(health.activeRuns == 2)
    }
    
    @Test("A cap that moved holds the runs registered from then on, and leaves the ones that are")
    func movedCapHoldsTheNextRuns() async throws {
        // Given
        let pool = WorkflowPool(maximumConcurrentSteps: 1, maximumActiveRuns: 2)
        let register = { (run: String) in
            try await pool.register(runID: run, workflowName: "wf", rootID: run, origin: .manual, principal: "t")
        }
        
        try await register("r1")
        try await register("r2")
        
        // When
        await pool.resize(maximumConcurrentSteps: 1, maximumActiveRuns: 1)
        
        // Then
        let refusal = await #expect(throws: RunCapExceeded.self) { try await register("r3") }
        
        #expect(refusal?.message.contains("active run cap (1)") == true, "\(refusal?.message ?? "")")
        #expect(await pool.snapshot().map(\.runID) == ["r1", "r2"])
        #expect(await pool.health().runCap == 1)
        
        await pool.unregister(runID: "r1")
        await #expect(throws: RunCapExceeded.self) { try await register("r3") }
        await pool.resize(maximumConcurrentSteps: 1, maximumActiveRuns: 2)
        try await register("r3")
        
        #expect(await pool.snapshot().map(\.runID) == ["r2", "r3"])
    }
    
    @Test("The same registration is not double-counted even at the cap")
    func registerIdempotentAtCap() async throws {
        // Given
        let pool = WorkflowPool(maximumConcurrentSteps: 1, maximumActiveRuns: 1)
        try await pool.register(runID: "r1", workflowName: "wf", rootID: "r1",
            origin: .manual, principal: "t")
        try await pool.register(runID: "r1", workflowName: "wf", rootID: "r1",
            origin: .manual, principal: "t")
        
        // When
        let health = await pool.health()
        
        // Then
        #expect(health.activeRuns == 1)
        #expect(health.refusedRuns == 0)
    }
    
    @Test("Unregistering frees a cap slot")
    func capFreesOnUnregister() async throws {
        // Given
        let pool = WorkflowPool(maximumConcurrentSteps: 1, maximumActiveRuns: 1)
        try await pool.register(runID: "r1", workflowName: "wf", rootID: "r1",
            origin: .manual, principal: "t")
        await pool.unregister(runID: "r1")
        try await pool.register(runID: "r2", workflowName: "wf", rootID: "r2",
            origin: .manual, principal: "t")
        
        // When
        let health = await pool.health()
        
        // Then
        #expect(health.activeRuns == 1)
    }
    
    @Test("Fails loudly at the run cap instead of passing silently")
    func dispatcherFailsLoudAtRunCap() async throws {
        // Given
        let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("forge-health-\(UUID().uuidString.prefix(6))")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try workflowFile(#"""
        failing: [nonzero_exit, timeout]
        body:
          - let: x
            value: { call: { procedure: shell, arguments: { command: ["/bin/echo", "ok"] } } }
        """#).write(
            to: directory.appendingPathComponent("echo3.yaml"), atomically: true, encoding: .utf8)
        let pool = WorkflowPool(maximumConcurrentSteps: 1, maximumActiveRuns: 1)
        
        let reader = try WorkflowReader(directory: directory)
        let runner = WorkflowRunner(
            workflows: reader,
            eventBus: WorkflowEventBus(),
            policyStore: PolicyStore(seed: ["*": ["*"]]),
            pool: pool,
            workRegistry: WorkRegistry(),
            tokenAuthority: TokenAuthority(),
            capabilities: CapabilitySet(
                shell: ShellExecutor(),
                agent: AgentService(backend: StubBackend("noop")),
                resources: ResourceReader(workingDirectory: WorkingDirectory(directory: nil)),
                services: ServiceMessenger(serviceBus: ServiceBus(), workRegistry: WorkRegistry())
            ))
        try await pool.register(runID: "occupier", workflowName: "other", rootID: "occupier",
            origin: .manual, principal: "t")
        let workflow = try await reader.workflow(at: "echo3.yaml")
        
        // When
        do {
            _ = try await runner.dispatch(
                workflow, inputs: [:], principal: "cli:t",
                origin: .rpc, mode: .awaited)
            
            // Then
            Issue.record("Dispatch beyond the run cap should be refused")
        } catch {
            #expect("\(error)".contains("active run cap"), "\(error)")
        }
    }
    
    @Test("The health snapshot aggregates trees and rate together")
    func healthSnapshotAggregatesTreesAndRate() async throws {
        // Given
        let pool = WorkflowPool(maximumConcurrentSteps: 2, maximumActiveRuns: 10)
        try await pool.register(runID: "a1", workflowName: "turn", rootID: "root-A",
            origin: .manual, principal: "t")
        try await pool.register(runID: "a2", workflowName: "bot-invoke", rootID: "root-A",
            origin: .manual, principal: "t")
        try await pool.register(runID: "b1", workflowName: "worker", rootID: "root-B",
            origin: .manual, principal: "t")
        
        // When
        let health = await pool.health()
        
        // Then
        #expect(health.activeRuns == 3)
        #expect(health.dispatchesLast60s == 3)
        #expect(health.trees.first?.rootID == "root-A")
        #expect(health.trees.first?.count == 2)
        #expect(health.trees.first?.names["bot-invoke"] == 1)
        #expect(health.oldestRuns.count == 3)
        #expect(health.slotsMax == 2)
        #expect(health.slotsFree == 2)
        #expect(health.waiters.isEmpty)
    }
    
    @Test("Advisory flags are derived from state")
    func advisoryFlags() {
        // Given
        typealias HealthSnapshot = WorkflowPool.HealthSnapshot
        let quiet = HealthSnapshot(slotsMax: 5, slotsFree: 5, waiters: [], activeRuns: 1, runCap: 256,
            refusedRuns: 0,
            oldestRuns: [.init(runID: "w", workflowName: "n", state: "running", ageMs: 1000)],
            trees: [.init(rootID: "r", count: 1, names: ["n": 1])],
            dispatchesLast60s: 2, refusedLast60s: 0)
        
        // When / Then
        #expect(WorkflowHealthMethod.computeFlags(quiet).isEmpty)
        let pastRefusalsOnly = HealthSnapshot(slotsMax: 5, slotsFree: 5, waiters: [], activeRuns: 1, runCap: 256,
            refusedRuns: 5,
            oldestRuns: [], trees: [],
            dispatchesLast60s: 2, refusedLast60s: 0)
        #expect(WorkflowHealthMethod.computeFlags(pastRefusalsOnly).isEmpty, "Accumulated refusals outside the window alone do not turn on the runs_refused flag")
        let noisy = HealthSnapshot(slotsMax: 5, slotsFree: 0,
            waiters: [.init(runID: "w1", waitedMs: 61_000)],
            activeRuns: 20, runCap: 256, refusedRuns: 3,
            oldestRuns: [.init(runID: "w2", workflowName: "n", state: "running", ageMs: 1_900_000)],
            trees: [.init(rootID: "r", count: 17, names: ["loop": 17])],
            dispatchesLast60s: 31, refusedLast60s: 3)
        let flags = WorkflowHealthMethod.computeFlags(noisy)
        let kinds = Set(flags.compactMap { flag in flag["kind"]?.stringValue })
        #expect(kinds == ["long_wait", "long_run", "big_tree", "high_rate", "runs_refused"])
        let byClass = Dictionary(grouping: flags, by: { flag in flag["class"]?.stringValue ?? "?" })
        .mapValues { group in Set(group.compactMap { flag in flag["kind"]?.stringValue }) }
        #expect(byClass["saturation"] == ["long_wait", "runs_refused"])
        #expect(byClass["anomaly"] == ["long_run", "big_tree", "high_rate"])
    }
    
    @Test("Every run and tree past its threshold is flagged with its row, past the five the lists show")
    func flagsCoverEveryRow() async throws {
        // Given
        let pool = WorkflowPool(maximumConcurrentSteps: 1)
        
        for root in 0..<6 {
            for run in 0..<WorkflowHealthMethod.Advisory.bigTreeRuns {
                try await pool.register(
                    runID: "r\(root)-\(run)", workflowName: "loop", rootID: "root-\(root)",
                    origin: .manual, principal: "t")
            }
        }
        
        // When
        let health = await pool.health(now: ContinuousClock.now.advanced(by: .seconds(1_801)))
        let flags = WorkflowHealthMethod.computeFlags(health)
        let result = try await WorkflowHealthMethod(pool: pool).handle(
            RPCRequest(id: "h", method: "workflow.health", params: [:]))
        
        // Then
        let longRuns = flags.filter { flag in flag["kind"] == "long_run" }
        let bigTrees = flags.filter { flag in flag["kind"] == "big_tree" }
        #expect(longRuns.count == 96)
        #expect(longRuns.allSatisfy { flag in flag["state"] == "queued" })
        #expect(bigTrees.count == 6)
        #expect(bigTrees.allSatisfy { flag in flag["names"] == ["loop": 16] })
        #expect(result["runs"]?["oldest"]?.arrayValue?.count == 5)
        #expect(result["runs"]?["trees"]?.arrayValue?.count == 5)
    }
    
    @Test("The refusal window clears itself without a restart, and the cumulative stat remains")
    func runsRefusedWindowSelfClears() async throws {
        // Given
        let pool = WorkflowPool(maximumConcurrentSteps: 1, maximumActiveRuns: 1)
        try await pool.register(runID: "r1", workflowName: "wf", rootID: "r1",
            origin: .manual, principal: "t")
        
        // When
        do {
            try await pool.register(runID: "r2", workflowName: "wf", rootID: "r2",
                origin: .manual, principal: "t")
            
            // Then
            Issue.record("Should be refused when the cap is reached")
        } catch {
            #expect(error is RunCapExceeded, "\(error)")
        }
        
        let healthNow = await pool.health()
        #expect(healthNow.refusedLast60s == 1, "Right after the refusal, inside the window, so the flag's basis is live")
        #expect(healthNow.refusedRuns == 1)
        let healthAfterMinute = await pool.health(now: ContinuousClock.now.advanced(by: .seconds(61)))
        #expect(healthAfterMinute.refusedLast60s == 0, "Outside the window: clears itself without a restart (no latching)")
        #expect(healthAfterMinute.refusedRuns == 1, "The cumulative stat persists")
    }
    
    // MARK: - Public
    // MARK: - Private
}
