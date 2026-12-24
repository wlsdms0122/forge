//
//  WorkflowSchedulerTickerTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/24/26.
//

import Foundation
import Testing
@testable import Forge

@Suite("WorkflowSchedulerTicker Tests")
struct WorkflowSchedulerTickerTests {
    // MARK: - Property
    private let fixture = SchedulerFixture("scheduler-ticker")

    // MARK: - Initializer
    // MARK: - Test
    @Test("An interval shorter than the tick fires at its own pace")
    func aShortIntervalKeepsItsPace() async throws {
        // Given
        let marker = try fixture.marker("short")
        let workflows = try fixture.temporary.make("wf")
        let schedules = try fixture.temporary.make("schedule")
        try fixture.write(
            fixture.markerWorkflow(path: "wf.yaml", marker: marker, tag: "x", sleep: 0), to: workflows)
        try "workflow: wf.yaml\nevery: 1s\n".write(
            to: schedules.appendingPathComponent("short.yaml"), atomically: true, encoding: .utf8)
        let reader = try fixture.reader(directory: workflows)
        let sut = WorkflowScheduler(
            workflows: reader,
            store: try fixture.scheduleStore(directory: schedules, ids: ["short": "wf.yaml"]),
            ledger: FireLedger(path: try fixture.temporary.file("ledger.json")),
            runner: fixture.runner(workflows: reader),
            tickIntervalSeconds: 5)

        // When
        let startedAt = ContinuousClock.now
        await sut.start()
        try await fixture.wait { fixture.read(marker).count >= 3 }
        let elapsed = ContinuousClock.now - startedAt
        await sut.stop()

        // Then
        #expect(elapsed < .seconds(15), "three ticks passed before the third fire")
    }

    // MARK: - Public
    // MARK: - Private
}
