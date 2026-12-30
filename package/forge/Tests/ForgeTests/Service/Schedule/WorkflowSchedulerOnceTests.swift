//
//  WorkflowSchedulerOnceTests.swift
//  ForgeTests
//
//  Created by JSilver on 8/8/26.
//

import Foundation
import Testing
import Yams
@testable import Forge

// once schedules: whether they stay or are removed after a single fire, and the outcome on resolution failure.
@Suite("WorkflowSchedulerOnce Tests", .exclusive(.logSink), .exclusive(.standardError))
struct WorkflowSchedulerOnceTests {
    // MARK: - Property
    private let fixture = SchedulerFixture("scheduler-once")

    // MARK: - Initializer
    // MARK: - Test
    @Test("A once that fails resolution is retained with a denied outcome, never collected")
    func onceResolveFailureIsRetainedWithDeniedOutcome() async throws {
        // Given
        let directory = try fixture.temporary.make("once-den")
        let marker = try fixture.temporary.make("once-den-m").appendingPathComponent("m")
        let (sut, ledger, onceFile) = try await fixture.onceScheduler(
            onceYAML: "id: bad\nworkflow: nope\nonce: \"2020-01-01 00:00:00\"\ntimezone: Asia/Seoul\n",
            onceFileName: "bad.yaml",
            directory: directory, marker: marker)

        // When
        let records = try await LogSinkCapture.capture("sched-once-denied") { capture in
            await sut.tickOnce()
            try await fixture.wait { await ledger.snapshot()["bad"]?.state != .pending }
            await sut.tickOnce()

            return capture.records(kind: "schedule.denied")
        }

        // Then
        #expect(
            records.contains { record in record.payload["schedule_id"] == .string("bad") },
            "even a once that fails resolution must leave a denied trace")
        #expect(fixture.read(marker) == "", "the workflow must not run")
        #expect(FileManager.default.fileExists(atPath: onceFile.path), "a once exhausted as denied is not collected; it must stay visible on the surface (list flag)")
        let record = await ledger.snapshot()["bad"]
        #expect(record?.state == .closed(.denied(reason: "workflow_missing")), "the ledger outcome must remain denied(reason)")
        #expect(fixture.read(marker) == "", "must not re-fire (the slot is exhausted)")
    }

    @Test(
        "A once whose run is refused as it is admitted stays, denied with the reason",
        arguments: [("run_cap_exceeded", false), ("daemon_shutting_down", true)]
    )
    func onceRefusedAtAdmissionIsRetained(reason: String, shutsDown: Bool) async throws {
        // Given
        let marker = try fixture.marker("refused-\(reason)")
        let workflows = try fixture.temporary.make("refused-wf")
        let schedules = try fixture.temporary.make("refused-sched")
        let file = schedules.appendingPathComponent("o.yaml")
        try fixture.write(
            fixture.markerWorkflow(path: "wf.yaml", marker: marker, tag: "1", sleep: 0), to: workflows)
        try "workflow: wf.yaml\nonce: \"2020-01-01 00:00:00\"\ntimezone: Asia/Seoul\n".made().write(
            to: file, atomically: true, encoding: .utf8)
        let pool = WorkflowPool(maximumConcurrentSteps: 1, maximumActiveRuns: 1)

        if shutsDown {
            await pool.beginShutdown()
        } else {
            try await pool.register(
                runID: "occupier", workflowName: "other", rootID: "occupier", origin: .rpc, principal: "t")
        }

        let reader = try fixture.reader(directory: workflows)
        let ledger = FireLedger(path: try fixture.temporary.file("refused.json"))
        let sut = WorkflowScheduler(
            workflows: reader,
            store: try await fixture.scheduleStore(directory: schedules),
            ledger: ledger,
            runner: fixture.runner(workflows: reader, pool: pool),
            tickIntervalSeconds: 1)

        // When
        await sut.tickOnce()
        try await fixture.wait { await ledger.snapshot()["o"]?.state != .pending }
        await sut.tickOnce()

        // Then
        #expect(FileManager.default.fileExists(atPath: file.path))
        #expect(await ledger.snapshot()["o"]?.state == .closed(.denied(reason: reason)))
        #expect(fixture.read(marker) == "")
    }

    @Test("A spent once written as a file is collected after firing")
    func writtenOnceFiresThenIsCollected() async throws {
        // Given
        let directory = try fixture.temporary.make("once-file")
        let marker = try fixture.temporary.make("once-file-m").appendingPathComponent("m")
        let (sut, ledger, onceFile) = try await fixture.onceScheduler(
            onceYAML: "id: one\nworkflow: wfonce.yaml\nonce: \"2020-01-01 00:00:00\"\ntimezone: Asia/Seoul\n",
            onceFileName: "one.yaml",
            directory: directory, marker: marker)

        // When
        await sut.tickOnce()
        try await fixture.wait { fixture.read(marker) == "1" }
        let fileAfterFire = FileManager.default.fileExists(atPath: onceFile.path)
        let fired = await ledger.lastAttempt(of: "one")
        await sut.tickOnce()
        try await Task.sleep(for: .milliseconds(300))

        // Then
        #expect(fileAfterFire, "the file stays right after firing; the next tick collects it")
        #expect(fired != nil, "the fire state must be recorded in the ledger")
        #expect(!FileManager.default.fileExists(atPath: onceFile.path), "the daemon must collect a spent once")
        #expect(fixture.read(marker) == "1", "the once must fire exactly once")
        let cleared = await ledger.lastAttempt(of: "one")
        #expect(cleared == nil, "the ledger entry must be cleaned up with the collection")
    }

    @Test("A spent once created through the store is collected after firing")
    func createdOnceFiresThenIsCollected() async throws {
        // Given
        let directory = try fixture.temporary.make("once-made")
        let marker = try fixture.temporary.make("once-made-m").appendingPathComponent("m")
        let (sut, ledger, store) = try await fixture.onceStage(directory: directory, marker: marker)
        try await store.create(Schedule(
            id: "made",
            workflow: "wfonce.yaml",
            trigger: .once(fireAt: Date(timeIntervalSince1970: 1_577_804_400), timezone: .seoul)),
            at: Date(timeIntervalSince1970: 0))
        let onceFile = directory.appendingPathComponent("made.yaml")

        // When
        await sut.tickOnce()
        try await fixture.wait { fixture.read(marker) == "1" }
        let fired = await ledger.lastAttempt(of: "made")
        await sut.tickOnce()
        try await Task.sleep(for: .milliseconds(300))

        // Then
        #expect(fired != nil, "the fire state must be recorded in the ledger")
        #expect(!FileManager.default.fileExists(atPath: onceFile.path), "the daemon must collect a spent once")
        let gone = await store.lookup("made")
        #expect(gone == nil, "a collected once is gone from the store")
        #expect(fixture.read(marker) == "1", "the once must fire exactly once")
        let cleared = await ledger.lastAttempt(of: "made")
        #expect(cleared == nil, "the ledger entry must be cleaned up with the collection")
    }

    @Test("One that was given another time after it fired is not spent, and fires again")
    func onceOfAnotherTimeFiresAgain() async throws {
        // Given
        let directory = try fixture.temporary.make("once-again")
        let marker = try fixture.marker("once-again")
        let (sut, ledger, file) = try await fixture.onceScheduler(
            onceYAML: "workflow: wfonce.yaml\nonce: \"2020-01-01 00:00:00\"\ntimezone: UTC\n",
            onceFileName: "o.yaml",
            directory: directory,
            marker: marker)
        try await ledger.recordAttempt(of: "o", slot: Date(timeIntervalSince1970: 1_500_000_000))
        await ledger.close("o", slot: Date(timeIntervalSince1970: 1_500_000_000), .launched)

        // When
        await sut.tickOnce()
        try await fixture.wait { await ledger.snapshot()["o"]?.state == .closed(.launched) }
        let isThere = FileManager.default.fileExists(atPath: file.path)
        try await fixture.wait { fixture.read(marker) == "1" }

        // Then
        #expect(isThere)
        #expect(fixture.read(marker) == "1")
    }

    @Test(
        "One that fires once heeds the run before it as any other does",
        arguments: [("skip", "S", FireLedger.OutcomeState.closed(.skipped)), ("queue", "SES", .closed(.launched))]
    )
    func onceHeedsTheRunBeforeIt(concurrency: String, marks: String, outcome: FireLedger.OutcomeState) async throws {
        // Given
        let marker = try fixture.marker("once-\(concurrency)")
        let sut = try await fixture.scheduler(
            workflows: [fixture.markerWorkflow(path: "wf.yaml", marker: marker, tag: "S", sleep: 1.5, endTag: "E")],
            scheduleYAML: ["a": "workflow: wf.yaml\nevery: 1h\nconcurrency: \(concurrency)\n"
                .made(at: Date().addingTimeInterval(-5_400))]
        )
        await sut.tickOnce()
        try await fixture.wait { fixture.read(marker) == "S" }
        try "workflow: wf.yaml\nonce: \"2020-01-01 00:00:00\"\ntimezone: UTC\nconcurrency: \(concurrency)\n".made()
            .write(
                to: fixture.temporary.url.appendingPathComponent("schedule/a.yaml"),
                atomically: true, encoding: .utf8)
        await sut.reload(with: DeclaredSchedules())
        try await sut.ledger.clear("a")

        // When
        await sut.tickOnce()
        let atOnce = fixture.read(marker)
        try await fixture.wait { await sut.ledger.snapshot()["a"]?.state == outcome }
        try await fixture.wait { fixture.read(marker).hasPrefix(marks) }

        // Then
        #expect(atOnce == "S")
        #expect(await sut.ledger.snapshot()["a"]?.state == outcome)
        #expect(fixture.read(marker).hasPrefix(marks))
        await sut.drain()
        #expect(await sut.store.lookup("a") != nil)
    }

    @Test("One that is disabled while it waits is gone once it was launched")
    func onceDisabledAsItWaitsIsCollected() async throws {
        // Given
        let marker = try fixture.marker("once-disabled")
        let sut = try await fixture.scheduler(
            workflows: [fixture.markerWorkflow(path: "wf.yaml", marker: marker, tag: "S", sleep: 1)],
            scheduleYAML: ["a": "workflow: wf.yaml\nevery: 1h\n".made(at: Date().addingTimeInterval(-5_400))]
        )
        await sut.tickOnce()
        try await fixture.wait { fixture.read(marker) == "S" }
        try await sut.store.delete(id: "a")
        try await sut.ledger.clear("a")
        try await sut.store.create(
            Schedule(id: "a", workflow: "wf.yaml", trigger: .once(fireAt: .fixture, timezone: .utc), maker: Principal.administrator),
            at: Date(timeIntervalSince1970: 0))
        await sut.tickOnce()

        // When
        try await sut.store.setEnabled(id: "a", enabled: false, authorizedWorkflow: "wf.yaml")
        await sut.tickOnce()
        let isWaiting = await sut.store.lookup("a") != nil
        await sut.drain()
        await sut.tickOnce()

        // Then
        #expect(isWaiting)
        #expect(fixture.read(marker) == "SS")
        #expect(await sut.store.lookup("a") == nil)
        #expect(await sut.ledger.snapshot()["a"] == nil)
    }

    @Test("A schedule's JSON integer is the Double its workflow's input declares")
    func scheduledIntegerFitsADoubleInput() async throws {
        // Given
        let marker = try fixture.marker("double")
        let sut = try await fixture.scheduler(
            workflows: [
                SchedulerFixture.WorkflowFixture(
                    path: "limited.yaml",
                    yaml: """
                    parameters: [ limit: "Double?" ]
                    failing: [nonzero_exit, timeout]
                    body:
                      - value: { call: { procedure: shell, arguments: { command: ["/bin/sh", "-c", "printf ran >> '\(marker.path)'"], timeout: { ref: limit } } } }
                    """
                )
            ],
            scheduleYAML: [
                "limited": """
                workflow: limited.yaml
                once: "2020-01-01 00:00:00"
                timezone: Asia/Seoul
                inputs: { limit: 30 }
                """
            ]
        )

        // When
        await sut.tickOnce()
        try await fixture.wait { fixture.read(marker) == "ran" }

        // Then
        #expect(fixture.read(marker) == "ran")
    }

    @Test("A recurring schedule's resolution failure is observed as a denied event")
    func recurringResolveFailureEmitsDeniedEvent() async throws {
        // Given
        let scheduler = try await fixture.scheduler(
            workflows: [],
            scheduleYAML: ["ghost": "id: ghost\nworkflow: nope\nevery: 1s\n"])
        let records = try await LogSinkCapture.capture("sched-denied") { capture in
            await scheduler.tickOnce()
            try await Task.sleep(for: .milliseconds(1_100))
            await scheduler.tickOnce()

            return capture.records()
        }
        let denied = records.filter { record in
            record.kind == "schedule.denied" && record.payload["schedule_id"] == .string("ghost")
        }

        // Then
        #expect(!denied.isEmpty, "a resolution failure must be observed as schedule.denied")
        #expect(
            denied.contains { record in record.payload["reason"] == .string("workflow_missing") },
            "denied must carry a machine-readable reason code")
        #expect(
            !records.contains { record in
                record.kind == "schedule.fired" && record.payload["schedule_id"] == .string("ghost")
            },
            "a fire that failed resolution must not be recorded as fired")
    }

    // MARK: - Private
}
