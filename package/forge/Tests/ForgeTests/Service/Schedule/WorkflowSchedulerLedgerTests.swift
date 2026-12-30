//
//  WorkflowSchedulerLedgerTests.swift
//  ForgeTests
//
//  Created by JSilver on 8/8/26.
//

import Foundation
import Testing
@testable import Forge

// Fire ledger — records slot outcomes, blocks divergence when persist fails, recovers from corruption.
@Suite("WorkflowSchedulerLedger Tests", .exclusive(.logSink), .exclusive(.standardError))
struct WorkflowSchedulerLedgerTests {
    // MARK: - Property
    private let fixture = SchedulerFixture("scheduler-ledger")

    // MARK: - Initializer
    // MARK: - Test
    @Test("The ledger records each slot's outcome")
    func ledgerRecordsSlotOutcomes() async throws {
        // Given
        let marker = try fixture.temporary.make("outcome").appendingPathComponent("m")
        let workflow = fixture.markerWorkflow(path: "wfo.yaml", marker: marker, tag: "S", sleep: 2.5)
        let wfDir = try fixture.temporary.make("outcome-wf")
        try fixture.write(workflow, to: wfDir)
        let reader = try fixture.reader(directory: wfDir)
        let schedDir = try fixture.temporary.make("outcome-sched")
        try "id: ok\nworkflow: wfo.yaml\nevery: 1s\nconcurrency: skip\n".made()
        .write(to: schedDir.appendingPathComponent("ok.yaml"), atomically: true, encoding: .utf8)
        try "id: ghost\nworkflow: nope\nevery: 1s\n".made()
        .write(to: schedDir.appendingPathComponent("ghost.yaml"), atomically: true, encoding: .utf8)
        let ledger = FireLedger(path: try fixture.temporary.make("outcome-led").appendingPathComponent("l.json"))
        let scheduler = WorkflowScheduler(
            workflows: reader,
            store: try await fixture.scheduleStore(directory: schedDir),
            ledger: ledger, runner: fixture.runner(workflows: reader), tickIntervalSeconds: 1)

        // When
        try await Task.sleep(for: .milliseconds(1_200))
        await scheduler.tickOnce()
        try await fixture.wait { await ledger.snapshot()["ok"]?.state != .pending }
        var snapshot = await ledger.snapshot()

        // Then
        #expect(snapshot["ok"]?.state == .closed(.launched), "a slot whose run was admitted must close as launched")
        #expect(snapshot["ghost"]?.state == .closed(.denied(reason: "workflow_missing")), "a slot that fails resolution must close as denied(reason) — the reason is embedded in the outcome")
        try await Task.sleep(for: .milliseconds(1_200))
        await scheduler.tickOnce()
        snapshot = await ledger.snapshot()
        #expect(snapshot["ok"]?.state == .closed(.skipped), "a slot abandoned by policy must close as skipped")
        try await Task.sleep(for: .milliseconds(2_000))
    }

    @Test("A fire the policy refuses closes as denied and starts no run")
    func policyRefusedFireClosesAsDenied() async throws {
        // Given
        let marker = try fixture.marker("policy")
        let workflow = fixture.markerWorkflow(path: "wfpol.yaml", marker: marker, tag: "P", sleep: 0)
        let wfDir = try fixture.temporary.make("policy-wf")
        try fixture.write(workflow, to: wfDir)
        let reader = try fixture.reader(directory: wfDir)
        let schedDir = try fixture.temporary.make("policy-sched")
        try "workflow: wfpol.yaml\nevery: 1s\n".made(by: "cli:make.yaml")
        .write(to: schedDir.appendingPathComponent("every.yaml"), atomically: true, encoding: .utf8)
        try "workflow: wfpol.yaml\nonce: \"2020-01-01 00:00:00\"\ntimezone: Asia/Seoul\n".made(by: "cli:make.yaml")
        .write(to: schedDir.appendingPathComponent("once.yaml"), atomically: true, encoding: .utf8)
        let ledger = FireLedger(path: try fixture.temporary.make("policy-led").appendingPathComponent("l.json"))
        let sut = WorkflowScheduler(
            workflows: reader,
            store: try await fixture.scheduleStore(directory: schedDir),
            ledger: ledger,
            runner: fixture.runner(workflows: reader, policy: ["user:*": ["*"]]),
            tickIntervalSeconds: 1)

        // When
        await sut.tickOnce()
        try await Task.sleep(for: .milliseconds(1_200))
        await sut.tickOnce()
        try await fixture.wait { await ledger.snapshot()["once"]?.state != .pending }
        let snapshot = await ledger.snapshot()

        // Then
        #expect(snapshot["every"]?.state == .closed(.denied(reason: "policy_denied")), "a repeating fire whose principal the policy refuses must close as denied(policy_denied)")
        #expect(snapshot["once"]?.state == .closed(.denied(reason: "policy_denied")), "a one-shot fire whose principal the policy refuses must close as denied(policy_denied)")
        #expect(fixture.read(marker) == "", "a refused fire must not run the workflow")
    }

    @Test("Pruning survives a transient decode failure")
    func ledgerPruneSurvivesTransientDecodeFailure() async throws {
        // Given
        // A denied once stays on disk with its ledger record, so the record's
        // fate follows the declaration alone and not the spent-once collection.
        let reader = try fixture.reader(directory: fixture.temporary.make("live-wf"))
        let schedDir = try fixture.temporary.make("live-sched")
        let schedFile = schedDir.appendingPathComponent("keep.yaml")
        let body = "id: keep\nworkflow: nope\nonce: \"2020-01-01 00:00:00\"\ntimezone: Asia/Seoul\n".made()
        try body.write(to: schedFile, atomically: true, encoding: .utf8)
        let ledger = FireLedger(path: try fixture.temporary.make("live-led").appendingPathComponent("l.json"))
        let scheduler = WorkflowScheduler(
            workflows: reader,
            store: try await fixture.scheduleStore(directory: schedDir),
            ledger: ledger, runner: fixture.runner(workflows: reader), tickIntervalSeconds: 1)

        // When
        await scheduler.tickOnce()
        try await Task.sleep(for: .milliseconds(300))
        let fired = await ledger.snapshot()["keep"]

        // Then
        #expect(fired != nil, "the fire attempt must remain in the ledger")
        try "id: [broken".write(to: schedFile, atomically: true, encoding: .utf8)
        await scheduler.reload(with: DeclaredSchedules())
        await scheduler.tickOnce()
        let duringBreak = await ledger.snapshot()["keep"]
        #expect(duringBreak != nil, "a decode failure is not declaration removal — wiping the fired ledger would re-fire the once on recovery")
        try body.write(to: schedFile, atomically: true, encoding: .utf8)
        await scheduler.reload(with: DeclaredSchedules())
        await scheduler.tickOnce()
        try await Task.sleep(for: .milliseconds(300))
        let restored = await ledger.snapshot()["keep"]
        #expect(restored?.attemptedSlot == fired?.attemptedSlot, "after recovery the same slot record persists — no re-fire (at-most-once)")
        try FileManager.default.removeItem(at: schedFile)
        await scheduler.reload(with: DeclaredSchedules())
        await scheduler.tickOnce()
        let afterRemove = await ledger.snapshot()["keep"]
        #expect(afterRemove == nil, "when the declaration is removed, the ledger must be pruned (GC preserved)")
    }

    @Test("On load, pending is normalized to unknown")
    func loadNormalizesPendingToUnknown() async throws {
        // Given
        let directory = try fixture.temporary.make("pend-led")
        let path = directory.appendingPathComponent("fire-ledger.json")
        let object = ["x": ["attempted_at": ISO8601.string(Date()), "outcome": "pending"]]
        try JSONSerialization.data(withJSONObject: object).write(to: path)
        let ledger = FireLedger(path: path)

        // When
        let record = await ledger.snapshot()["x"]

        // Then
        #expect(record?.state == .unknown, "pending on disk means the outcome is unknown — must normalize to unknown")
    }

    @Test("On persist failure it throws and leaves in-memory state clean")
    func recordThrowsOnPersistFailureAndKeepsInMemoryClean() async throws {
        // Given
        let ledger = FireLedger(path: try fixture.unwritableLedgerPath("rec"))
        do {

            // When
            try await ledger.recordAttempt(of: "x", slot: .fixture)

            // Then
            Issue.record("record must throw on persist failure")
        } catch {  }
        let fired = await ledger.lastAttempt(of: "x")
        #expect(fired == nil, "on disk persist failure, in-memory must not update either (blocks divergence)")
    }

    @Test("When persist fails, firing is deferred — at-most-once is upheld")
    func fireDeferredWhenPersistFails() async throws {
        // Given
        let marker = try fixture.temporary.make("persist-fail-m").appendingPathComponent("m")
        let workflow = fixture.markerWorkflow(path: "wfp.yaml", marker: marker, tag: "p", sleep: 0.1)
        let scheduler = try await fixture.scheduler(
            workflows: [workflow],
            scheduleYAML: ["o": "id: o\nworkflow: wfp.yaml\nonce: \"2020-01-01 00:00:00\"\ntimezone: Asia/Seoul\n"],
            ledgerPath: try fixture.unwritableLedgerPath("fire"))

        // When
        await scheduler.tickOnce()
        try await Task.sleep(for: .milliseconds(400))

        // Then
        #expect(fixture.read(marker) == "", "must not fire without a durable anchor (the buggy version yields 'p')")
    }

    @Test("No double fire across restart after persist recovers")
    func noDoubleFireAcrossRestartAfterPersistRecovers() async throws {
        // Given
        let base = try fixture.temporary.make("restart")
        let blocker = base.appendingPathComponent("blocker")
        try Data("x".utf8).write(to: blocker)
        let ledgerPath = blocker.appendingPathComponent("sub").appendingPathComponent("l.json")
        let marker = try fixture.temporary.make("restart-m").appendingPathComponent("m")
        let workflow = fixture.markerWorkflow(path: "wfr.yaml", marker: marker, tag: "o", sleep: 0.1)
        let onceYAML = "id: o\nworkflow: wfr.yaml\nonce: \"2020-01-01 00:00:00\"\ntimezone: Asia/Seoul\n"
        let schedA = try await fixture.scheduler(
            workflows: [workflow], scheduleYAML: ["o": onceYAML], ledgerPath: ledgerPath)

        // When
        await schedA.tickOnce()
        try await Task.sleep(for: .milliseconds(400))

        // Then
        #expect(fixture.read(marker) == "", "tickA (ledger broken): must not fire")
        try FileManager.default.removeItem(at: blocker)
        let schedB = try await fixture.scheduler(
            workflows: [workflow], scheduleYAML: ["o": onceYAML], ledgerPath: ledgerPath)
        await schedB.tickOnce()
        try await fixture.wait { fixture.read(marker) == "o" }
        #expect(fixture.read(marker) == "o", "restart after recovery: must fire exactly once (the buggy version yields 'oo')")
    }

    @Test("clear and prune also throw on persist failure and protect memory")
    func clearAndPruneThrowOnPersistFailureKeepingInMemory() async throws {
        // Given
        let directory = try fixture.temporary.make("cp-led")
        let path = directory.appendingPathComponent("l.json")
        let ledger = FireLedger(path: path)

        // When
        try await ledger.recordAttempt(of: "k", slot: .fixture)
        let seeded = await ledger.lastAttempt(of: "k")

        // Then
        #expect(seeded != nil)
        try FileManager.default.removeItem(at: path)
        try FileManager.default.createDirectory(at: path, withIntermediateDirectories: true)
        do {
            try await ledger.clear("k")
            Issue.record("clear must throw on persist failure")
        } catch {  }
        let afterClear = await ledger.lastAttempt(of: "k")
        #expect(afterClear != nil, "on clear persist failure the in-memory entry is kept (the safe direction)")
        do {
            try await ledger.prune(keeping: [])
            Issue.record("prune must throw on persist failure")
        } catch {  }
        let afterPrune = await ledger.lastAttempt(of: "k")
        #expect(afterPrune != nil, "on prune persist failure the in-memory entry is kept")
    }

    @Test("A corrupt ledger is surfaced, not silently skipped")
    func loadCorruptLedgerSurfacesNotSilent() async throws {
        // Given
        let directory = try fixture.temporary.make("corrupt-led")
        let path = directory.appendingPathComponent("fire-ledger.json")
        try "[1,2,3]".write(to: path, atomically: true, encoding: .utf8)
        var ledger: FireLedger?

        // When
        let error = try await StandardErrorCapture.capture { ledger = FireLedger(path: path) }
        let snapshot = await ledger!.snapshot()

        // Then
        #expect(snapshot.isEmpty, "an unparsable ledger degrades to empty")
        #expect(error.contains("fire-ledger") && error.contains("re-fire"), "a ledger that exists but cannot be read must surface (the buggy version is silent)")
    }

    @Test("A repeating schedule that never fired counts from its creation, however often the daemon restarts")
    func firstFireCountsFromCreation() async throws {
        // Given
        let marker = try fixture.marker("created")
        let created = Date().addingTimeInterval(-5_400)
        let workflow = fixture.markerWorkflow(path: "wfcreated.yaml", marker: marker, tag: "x", sleep: 0)
        let sut = try await fixture.scheduler(
            workflows: [workflow],
            scheduleYAML: [
                "overdue": "workflow: wfcreated.yaml\nevery: 1h\n".made(at: created),
                "early": "workflow: wfcreated.yaml\nevery: 1d\n".made(at: created)
            ]
        )

        // When
        await sut.tickOnce()
        try await fixture.wait { !fixture.read(marker).isEmpty }

        // Then
        #expect(fixture.read(marker) == "x")
    }

    @Test(
        "A slot that passed while the schedule was disabled does not fire once it is enabled, nor after a restart",
        arguments: ["every: 1h", "once: \"2020-01-01 00:00:00\"\ntimezone: Asia/Seoul"]
    )
    func slotsPassedWhileDisabledDoNotFire(trigger: String) async throws {
        // Given
        let marker = try fixture.marker("enabled")
        let workflow = fixture.markerWorkflow(path: "wfenabled.yaml", marker: marker, tag: "x", sleep: 0)
        let sut = try await fixture.scheduler(
            workflows: [workflow],
            scheduleYAML: ["e": "workflow: wfenabled.yaml\n\(trigger)\n".made(at: Date().addingTimeInterval(-5_400))]
        )

        // When
        try await sut.store.setEnabled(id: "e", enabled: false, authorizedWorkflow: "wfenabled.yaml")
        try await sut.store.setEnabled(id: "e", enabled: true, authorizedWorkflow: "wfenabled.yaml")
        await sut.tickOnce()
        await restarted(sut).tickOnce()
        try await Task.sleep(for: .milliseconds(400))

        // Then
        #expect(fixture.read(marker) == "")
        #expect(await sut.store.lookup("e")?.standing.isEnabled == true)
    }

    @Test("A schedule enabled again between two ticks counts from then, and a slot that passes while the daemon is down fires once")
    func anEnabledScheduleCountsFromItsEnabling() async throws {
        // Given
        let marker = try fixture.marker("again")
        let workflow = fixture.markerWorkflow(path: "wfagain.yaml", marker: marker, tag: "x", sleep: 0)
        let sut = try await fixture.scheduler(
            workflows: [workflow],
            scheduleYAML: ["e": "workflow: wfagain.yaml\nevery: 2s\n"]
        )
        await sut.tickOnce()
        try await Task.sleep(for: .milliseconds(2_100))

        // When
        try await sut.store.setEnabled(id: "e", enabled: false, authorizedWorkflow: "wfagain.yaml")
        try await sut.store.setEnabled(id: "e", enabled: true, authorizedWorkflow: "wfagain.yaml")
        await sut.tickOnce()
        try await Task.sleep(for: .milliseconds(400))
        let enabled = fixture.read(marker)
        try await Task.sleep(for: .milliseconds(1_800))
        await restarted(sut).tickOnce()
        try await Task.sleep(for: .milliseconds(400))

        // Then
        #expect(enabled == "")
        #expect(fixture.read(marker) == "x")
    }

    @Test("A fast-forwarded anchor survives restart")
    func fastForwardAnchorIsDurable() async throws {
        // Given
        let marker = try fixture.temporary.make("ff").appendingPathComponent("m")
        let workflow = fixture.markerWorkflow(path: "wfff.yaml", marker: marker, tag: "x", sleep: 0)
        let ledgerPath = try fixture.temporary.make("ff-ledger").appendingPathComponent("fire-ledger.json")
        let now = Date()
        try JSONSerialization
        .data(withJSONObject: ["ff": ISO8601.string(now.addingTimeInterval(-5))], options: [])
        .write(to: ledgerPath)
        let scheduler = try await fixture.scheduler(
            workflows: [workflow],
            scheduleYAML: ["ff": "id: ff\nworkflow: wfff.yaml\nevery: 1s\n".made(at: now.addingTimeInterval(-60))],
            ledgerPath: ledgerPath)

        // When
        await scheduler.tickOnce()
        let raw = try JSONSerialization.jsonObject(with: Data(contentsOf: ledgerPath)) as! [String: [String: String]]

        // Then
        let attemptedAt = try #require(raw["ff"]?["attempted_at"])
        let anchor = try #require(ISO8601.parse(attemptedAt))
        #expect(anchor > now.addingTimeInterval(-1.5), "fast-forward anchor not durable — ledger kept a stale slot; a restart would re-fire skipped slots")
    }

    // MARK: - Private
    // The scheduler of a daemon started again over the same state.
    private func restarted(_ scheduler: WorkflowScheduler) async -> WorkflowScheduler {
        let store = await scheduler.store

        return WorkflowScheduler(
            workflows: await scheduler.workflows,
            store: await ScheduleStore.started(directory: store.directory, standingFile: store.standingFile),
            ledger: await scheduler.ledger,
            runner: await scheduler.runner,
            tickIntervalSeconds: 1
        )
    }
}
