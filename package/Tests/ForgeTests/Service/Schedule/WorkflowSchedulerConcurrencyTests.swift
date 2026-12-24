//
//  WorkflowSchedulerConcurrencyTests.swift
//  ForgeTests
//
//  Created by JSilver on 8/8/26.
//

import Foundation
import Testing
@testable import Forge

// How overlapping fires are handled — skip/queue/replace policies and non-blocking firing.
@Suite("WorkflowSchedulerConcurrency Tests")
struct WorkflowSchedulerConcurrencyTests {
    // MARK: - Property
    private let fixture = SchedulerFixture("scheduler-concurrency")

    // MARK: - Initializer
    // MARK: - Test
    @Test("Fires do not block each other and schedules run concurrently")
    func fireIsNonBlockingAndRunsSchedulesConcurrently() async throws {
        // Given
        let marker = try fixture.temporary.make("nb").appendingPathComponent("m")
        let wfA = fixture.markerWorkflow(path: "wfa.yaml", marker: marker, tag: "A", sleep: 30, endTag: "a")
        let wfB = fixture.markerWorkflow(path: "wfb.yaml", marker: marker, tag: "B", sleep: 30, endTag: "b")
        let scheduler = try await fixture.scheduler(
            workflows: [wfA, wfB],
            scheduleYAML: [
                "a": "id: a\nworkflow: wfa.yaml\nevery: 1s\n",
                "b": "id: b\nworkflow: wfb.yaml\nevery: 1s\n",
        ])
        try await Task.sleep(for: .milliseconds(1_100))

        // When
        await scheduler.tickOnce()
        try await fixture.wait { fixture.read(marker).count == 2 }
        let output = fixture.read(marker)
        await scheduler.stop()

        // Then
        #expect(output.sorted() == ["A", "B"], "both must be running, neither ended (marker: '\(output)')")
    }

    @Test("The skip policy drops an overlapping fire")
    func skipPolicyDropsOverlappingFire() async throws {
        // Given
        let marker = try fixture.temporary.make("skip").appendingPathComponent("m")
        let workflow = fixture.markerWorkflow(path: "wfslow.yaml", marker: marker, tag: "x", sleep: 3)
        let scheduler = try await fixture.scheduler(
            workflows: [workflow],
            scheduleYAML: ["s": "id: s\nworkflow: wfslow.yaml\nevery: 1s\nconcurrency: skip\n"])

        // When
        try await Task.sleep(for: .milliseconds(1_200))
        await scheduler.tickOnce()
        try await fixture.wait { fixture.read(marker) == "x" }
        try await Task.sleep(for: .milliseconds(1_100))
        await scheduler.tickOnce()
        try await Task.sleep(for: .milliseconds(1_400))

        // Then
        #expect(fixture.read(marker) == "x", "the second fire must be skipped, leaving exactly one run")
    }

    @Test("The queue policy lines fires up instead of dropping them")
    func queuePolicySerializesOverlappingFire() async throws {
        // Given
        let marker = try fixture.temporary.make("queue").appendingPathComponent("m")
        let workflow = fixture.markerWorkflow(path: "wfq.yaml", marker: marker, tag: "S", sleep: 3, endTag: "E")
        let scheduler = try await fixture.scheduler(
            workflows: [workflow],
            scheduleYAML: ["q": "id: q\nworkflow: wfq.yaml\nevery: 1s\n"])
        try await Task.sleep(for: .milliseconds(1_200))
        await scheduler.tickOnce()
        try await fixture.wait { fixture.read(marker) == "S" }
        try await Task.sleep(for: .milliseconds(1_100))

        // When
        await scheduler.tickOnce()
        let queued = fixture.read(marker)
        try await fixture.wait { fixture.read(marker).count == 4 }

        // Then
        #expect(queued == "S", "a queued fire must also be non-blocking — waiting for the prior run belongs inside the task")
        #expect(fixture.read(marker) == "SESE", "queue must run serially without overlap (SSEE=overlap, SE=drop)")
    }

    @Test("The replace policy cancels the previous run and starts fresh")
    func replacePolicyCancelsPreviousRun() async throws {
        // Given
        let marker = try fixture.temporary.make("replace").appendingPathComponent("m")
        let workflow = fixture.markerWorkflow(path: "wfr.yaml", marker: marker, tag: "S", sleep: 3, endTag: "E")
        let scheduler = try await fixture.scheduler(
            workflows: [workflow],
            scheduleYAML: ["r": "id: r\nworkflow: wfr.yaml\nevery: 1s\nconcurrency: replace\n"])

        // When
        try await Task.sleep(for: .milliseconds(1_200))
        await scheduler.tickOnce()
        try await fixture.wait { fixture.read(marker) == "S" }
        try await Task.sleep(for: .milliseconds(1_100))
        await scheduler.tickOnce()
        try await fixture.wait { fixture.read(marker).count == 3 }

        // Then
        #expect(fixture.read(marker) == "SSE", "replace must cancel run1 before its E and run run2 to completion (SESE=cancel failed, SE=drop)")
    }

    @Test("When the new run fails resolution, the prior run is kept alive")
    func replaceResolveFailureKeepsPriorRunAlive() async throws {
        // Given
        let marker = try fixture.temporary.make("den-rep").appendingPathComponent("m")
        let workflow = fixture.markerWorkflow(path: "wfr.yaml", marker: marker, tag: "S", sleep: 3, endTag: "E")
        let wfDir = try fixture.temporary.make("den-rep-wf")
        try fixture.write(workflow, to: wfDir)
        let reader = try fixture.reader(directory: wfDir)
        let schedDir = try fixture.temporary.make("den-rep-sched")
        try "id: r\nworkflow: wfr.yaml\nevery: 1s\nconcurrency: replace\n"
        .write(to: schedDir.appendingPathComponent("r.yaml"), atomically: true, encoding: .utf8)
        let scheduler = WorkflowScheduler(
            workflows: reader,
            store: try fixture.scheduleStore(directory: schedDir, ids: ["r": "wfr.yaml"]),
            ledger: FireLedger(path: try fixture.temporary.make("den-rep-led").appendingPathComponent("l.json")),
            runner: fixture.runner(workflows: reader),
            tickIntervalSeconds: 1
        )

        // When
        try await Task.sleep(for: .milliseconds(1_200))
        await scheduler.tickOnce()
        try await fixture.wait { fixture.read(marker) == "S" }
        try FileManager.default.removeItem(at: wfDir.appendingPathComponent("wfr.yaml"))
        try await Task.sleep(for: .milliseconds(1_100))
        await scheduler.tickOnce()
        try await fixture.wait { fixture.read(marker).count == 2 }

        // Then
        #expect(fixture.read(marker) == "SE", "a replace fire that fails resolution must not cancel the prior run (S=cancelled, SSE-like=re-fired)")
    }

    @Test(
        "A schedule deleted or disabled fires no more, and what it fired runs to its end, running or queued",
        arguments: [true, false], [1, 3]
    )
    func whatFiredOutlivesItsSchedule(deletes: Bool, fires: Int) async throws {
        // Given
        let marker = try fixture.marker("outlives")
        let workflow = fixture.markerWorkflow(path: "wfd.yaml", marker: marker, tag: "S", sleep: 2.6, endTag: "E")
        let sut = try await fixture.scheduler(
            workflows: [workflow],
            scheduleYAML: ["d": "id: d\nworkflow: wfd.yaml\nevery: 1s\n"])

        for _ in 0..<fires {
            try await Task.sleep(for: .milliseconds(1_100))
            await sut.tickOnce()
        }

        // When
        if deletes {
            try await sut.store.delete(id: "d")
        } else {
            try await sut.store.setEnabled(id: "d", enabled: false, authorizedWorkflow: "wfd.yaml")
        }

        for _ in 0..<(3 * fires + 1) {
            await sut.tickOnce()
            try await Task.sleep(for: .milliseconds(1_100))
        }

        try await fixture.wait { fixture.read(marker).count == 2 * fires }

        // Then
        #expect(fixture.read(marker) == String(repeating: "SE", count: fires))
    }

    @Test("After a stall, missed slots are not fired in a burst")
    func everyDoesNotBurstAfterStall() async throws {
        // Given
        let marker = try fixture.temporary.make("burst").appendingPathComponent("m")
        let workflow = fixture.markerWorkflow(path: "wfb.yaml", marker: marker, tag: "x", sleep: 0.1)
        let scheduler = try await fixture.scheduler(
            workflows: [workflow],
            scheduleYAML: ["e": "id: e\nworkflow: wfb.yaml\nevery: 1h\n"])
        try FileManager.default.setAttributes(
            [.modificationDate: Date().addingTimeInterval(-3.5 * 3_600)],
            ofItemAtPath: fixture.temporary.url.appendingPathComponent("schedule/e.yaml").path
        )

        // When
        await scheduler.tickOnce()
        await scheduler.tickOnce()
        try await fixture.wait { !fixture.read(marker).isEmpty }
        try await Task.sleep(for: .milliseconds(500))

        // Then
        #expect(fixture.read(marker) == "x", "after a stall it must catch up exactly once (a burst yields 'xx' or more)")
    }

    // MARK: - Private
}
