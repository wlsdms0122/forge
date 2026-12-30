//
//  WorkflowSchedulerAdmissionTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/26/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("WorkflowSchedulerAdmission Tests", .exclusive(.logSink))
struct WorkflowSchedulerAdmissionTests {
    // MARK: - Property
    private let fixture = SchedulerFixture("scheduler-admission")
    
    // MARK: - Initializer
    // MARK: - Test
    @Test("A fire whose run is refused at admission is recorded as denied, not as fired")
    func refusedFireIsNotRecordedAsFired() async throws {
        // Given
        let workflows = try fixture.temporary.make("unfired-wf")
        let schedules = try fixture.temporary.make("unfired-sched")
        try fixture.write(.init(path: "wf.yaml", yaml: "returns: Int\nresult: 1"), to: workflows)
        let pool = WorkflowPool(maximumConcurrentSteps: 1, maximumActiveRuns: 1)
        try await pool.register(
            runID: "occupier",
            workflowName: "other",
            rootID: "occupier",
            origin: .rpc,
            principal: "t"
        )
        let reader = try fixture.reader(directory: workflows)
        let ledger = FireLedger(path: try fixture.temporary.file("unfired.json"))
        
        for (id, isRefused) in [("unfired", true), ("fired", false)] {
            try "workflow: wf.yaml\nonce: \"2020-01-01 00:00:00\"\ntimezone: Asia/Seoul\n".write(
                to: schedules.appendingPathComponent("\(id).yaml"),
                atomically: true,
                encoding: .utf8
            )
            
            if !isRefused { await pool.unregister(runID: "occupier") }
            
            let sut = WorkflowScheduler(
                workflows: reader,
                store: try fixture.scheduleStore(directory: schedules, ids: [id: "wf.yaml"]),
                ledger: ledger,
                runner: fixture.runner(workflows: reader, pool: pool),
                tickIntervalSeconds: 1
            )
            
            // When
            let kinds = try await LogSinkCapture.capture(id) { capture in
                await sut.tickOnce()
                try await fixture.wait { await ledger.snapshot()[id]?.state != .pending }
                try await fixture.wait {
                    capture.records().contains { record in record.payload["schedule_id"] == .string(id) }
                }
                try await Task.sleep(for: .milliseconds(100))
                
                return capture.records()
                    .filter { record in record.payload["schedule_id"] == .string(id) }
                    .map(\.kind)
            }
            
            // Then
            #expect(kinds == [isRefused ? "schedule.denied" : "schedule.fired"])
        }
    }
    
    @Test("A repeating fire that waits for no run closes by whether its own was admitted", arguments: [true, false])
    func repeatingFireClosesByItsAdmission(isRefused: Bool) async throws {
        // Given
        let workflows = try fixture.temporary.make("repeating-wf")
        let schedules = try fixture.temporary.make("repeating-sched")
        try fixture.write(.init(path: "wf.yaml", yaml: "returns: Int\nresult: 1"), to: workflows)
        try "workflow: wf.yaml\nevery: 1s\n".write(
            to: schedules.appendingPathComponent("again.yaml"),
            atomically: true,
            encoding: .utf8
        )
        let pool = WorkflowPool(maximumConcurrentSteps: 1, maximumActiveRuns: 1)
        
        if isRefused {
            try await pool.register(
                runID: "occupier",
                workflowName: "other",
                rootID: "occupier",
                origin: .rpc,
                principal: "t"
            )
        }
        
        let reader = try fixture.reader(directory: workflows)
        let ledger = FireLedger(path: try fixture.temporary.file("repeating.json"))
        let sut = WorkflowScheduler(
            workflows: reader,
            store: try fixture.scheduleStore(directory: schedules, ids: ["again": "wf.yaml"]),
            ledger: ledger,
            runner: fixture.runner(workflows: reader, pool: pool),
            tickIntervalSeconds: 1
        )
        
        // When
        try await Task.sleep(for: .milliseconds(1_200))
        await sut.tickOnce()
        try await fixture.wait { await ledger.snapshot()["again"]?.state != .pending }
        
        // Then
        #expect(
            await ledger.snapshot()["again"]?.state
                == .closed(isRefused ? .denied(reason: "run_cap_exceeded") : .launched)
        )
    }
    
    @Test("A fire that waits for the run before it has no outcome until its turn")
    func waitingFireClosesAtItsTurn() async throws {
        // Given
        let marker = try fixture.marker("waiting")
        let sut = try await fixture.scheduler(
            workflows: [fixture.markerWorkflow(path: "wf.yaml", marker: marker, tag: "S", sleep: 2.5, endTag: "E")],
            scheduleYAML: ["waiting": "workflow: wf.yaml\nevery: 1s\nconcurrency: queue\n"]
        )
        try await Task.sleep(for: .milliseconds(1_200))
        await sut.tickOnce()
        try await fixture.wait { fixture.read(marker) == "S" }
        
        // When
        try await Task.sleep(for: .milliseconds(1_200))
        await sut.tickOnce()
        let waiting = await sut.ledger.snapshot()["waiting"]?.state
        try await fixture.wait { fixture.read(marker) == "SES" }
        let begun = await sut.ledger.snapshot()["waiting"]?.state
        await sut.stop()
        
        // Then
        #expect(waiting == .pending)
        #expect(begun == .closed(.launched))
    }
    
    @Test("A fire that waits is denied by the time a scheduler of an ending daemon is drained")
    func waitingFireIsDeniedAsTheDaemonEnds() async throws {
        // Given
        let workflows = try fixture.temporary.make("ending-wf")
        let schedules = try fixture.temporary.make("ending-sched")
        let marker = try fixture.marker("ending")
        try fixture.write(
            fixture.markerWorkflow(path: "wf.yaml", marker: marker, tag: "S", sleep: 30),
            to: workflows
        )
        try "workflow: wf.yaml\nevery: 1s\nconcurrency: queue\n".write(
            to: schedules.appendingPathComponent("ending.yaml"),
            atomically: true,
            encoding: .utf8
        )
        let pool = WorkflowPool(maximumConcurrentSteps: 1, maximumActiveRuns: 4)
        let reader = try fixture.reader(directory: workflows)
        let ledger = FireLedger(path: try fixture.temporary.file("ending.json"))
        let sut = WorkflowScheduler(
            workflows: reader,
            store: try fixture.scheduleStore(directory: schedules, ids: ["ending": "wf.yaml"]),
            ledger: ledger,
            runner: fixture.runner(workflows: reader, pool: pool),
            tickIntervalSeconds: 1
        )
        try await Task.sleep(for: .milliseconds(1_200))
        await sut.tickOnce()
        try await fixture.wait { fixture.read(marker) == "S" }
        try await Task.sleep(for: .milliseconds(1_200))
        await sut.tickOnce()
        
        // When
        await pool.beginShutdown()
        await sut.stop()
        await sut.drain()
        
        // Then
        #expect(await ledger.snapshot()["ending"]?.state == .closed(.denied(reason: "daemon_shutting_down")))
        #expect(fixture.read(marker) == "S")
    }
    
    @Test("A fire of a schedule that fires once is denied by the time a scheduler of an ending daemon is drained")
    func fireOnceIsDeniedAsTheDaemonEnds() async throws {
        // Given
        let workflows = try fixture.temporary.make("ending-once-wf")
        let schedules = try fixture.temporary.make("ending-once-sched")
        try fixture.write(.init(path: "wf.yaml", yaml: "returns: Int\nresult: 1"), to: workflows)
        try "workflow: wf.yaml\nonce: \"2020-01-01 00:00:00\"\ntimezone: Asia/Seoul\n".write(
            to: schedules.appendingPathComponent("ending-once.yaml"),
            atomically: true,
            encoding: .utf8
        )
        let pool = WorkflowPool(maximumConcurrentSteps: 1, maximumActiveRuns: 4)
        let reader = try fixture.reader(directory: workflows)
        let ledger = FireLedger(path: try fixture.temporary.file("ending-once.json"))
        let sut = WorkflowScheduler(
            workflows: reader,
            store: try fixture.scheduleStore(directory: schedules, ids: ["ending-once": "wf.yaml"]),
            ledger: ledger,
            runner: fixture.runner(workflows: reader, pool: pool),
            tickIntervalSeconds: 1
        )
        await pool.beginShutdown()
        await sut.tickOnce()
        
        // When
        await sut.stop()
        await sut.drain()
        
        // Then
        #expect(await ledger.snapshot()["ending-once"]?.state == .closed(.denied(reason: "daemon_shutting_down")))
    }
    
    // MARK: - Public
    // MARK: - Private
}
