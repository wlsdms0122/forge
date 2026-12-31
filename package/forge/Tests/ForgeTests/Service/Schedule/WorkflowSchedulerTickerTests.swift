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
    enum Waking: CaseIterable {
        case made
        case enabled
        case read
    }

    // MARK: - Property
    private let fixture = SchedulerFixture("scheduler-ticker")

    // MARK: - Initializer
    // MARK: - Test
    @Test("One that repeats fires again and again with nothing but its times to wake it")
    func itsTimesWakeIt() async throws {
        // Given
        let marker = try fixture.marker("short")
        let sut = try await scheduler(marker: marker, schedules: ["short": "workflow: wf.yaml\nevery: 1s\n"])

        // When
        await sut.start()
        try await fixture.wait { fixture.read(marker).count >= 3 }
        await sut.stop()

        // Then
        #expect(fixture.read(marker).count >= 3)
    }

    @Test("A scheduler at rest looks again as a schedule is made, enabled or read", arguments: Waking.allCases)
    func aChangeWakesIt(by waking: Waking) async throws {
        // Given
        let marker = try fixture.marker("woken")
        let sut = try await scheduler(
            marker: marker,
            schedules: waking == .enabled
                ? ["a": "workflow: wf.yaml\nevery: 1s\n".made(enabled: false)]
                : [:]
        )
        await sut.start()
        try await Task.sleep(for: .milliseconds(1_500))

        // When
        switch waking {
        case .made:
            let now = Date()
            try await sut.create(
                Schedule(
                    id: "a",
                    workflow: "wf.yaml",
                    trigger: .once(fireAt: now.addingTimeInterval(1), timezone: .utc),
                    maker: Principal.administrator),
                at: now)

        case .enabled:
            try await sut.setEnabled(id: "a", enabled: true, authorizedWorkflow: "wf.yaml")

        case .read:
            try "workflow: wf.yaml\nevery: 1s\n".made().write(
                to: fixture.temporary.url.appendingPathComponent("schedule/a.yaml"),
                atomically: true, encoding: .utf8)
            await sut.reload(with: DeclaredSchedules())
        }

        try await fixture.wait { !fixture.read(marker).isEmpty }
        await sut.stop()

        // Then
        #expect(!fixture.read(marker).isEmpty)
    }

    @Test("One that fires once is gone as its run is launched, and not as that ends")
    func aLaunchWakesIt() async throws {
        // Given
        let marker = try fixture.marker("spent")
        let sut = try await scheduler(
            marker: marker,
            sleep: 30,
            schedules: ["o": "workflow: wf.yaml\nonce: \"2020-01-01 00:00:00\"\ntimezone: UTC\n"]
        )

        // When
        await sut.start()
        try await fixture.wait { await sut.store.lookup("o") == nil }
        let isGone = await sut.store.lookup("o") == nil
        await sut.stop()
        await sut.drain()

        // Then
        #expect(isGone)
        #expect(await sut.ledger.snapshot()["o"] == nil)
    }

    @Test("Looked at before its time a schedule does not fire, and hours after it fires once")
    func firesOnceHoweverLate() async throws {
        // Given
        let marker = try fixture.marker("late")
        let made = Date(timeIntervalSince1970: 1_700_000_000)
        let sut = try await scheduler(
            marker: marker, schedules: ["a": "workflow: wf.yaml\nevery: 1h\nconcurrency: queue\n".made(at: made)])

        // When
        let early = await sut.tick(at: made.addingTimeInterval(3_599))
        let isEarlyFired = await sut.ledger.snapshot()["a"] != nil
        let late = await sut.tick(at: made.addingTimeInterval(3_600 * 8 + 60))
        await sut.drain()

        // Then
        #expect(early == made.addingTimeInterval(3_600))
        #expect(!isEarlyFired)
        #expect(late == made.addingTimeInterval(3_600 * 9))
        #expect(fixture.read(marker) == "x")
        #expect(await sut.ledger.lastAttempt(of: "a") == made.addingTimeInterval(3_600 * 8))
    }

    @Test("It rests for a day at the longest")
    func restsForADay() async throws {
        // Given
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let sut = try await scheduler(
            marker: try fixture.marker("day"), schedules: ["a": "workflow: wf.yaml\nevery: 30d\n".made(at: now)])

        // When
        let next = await sut.tick(at: now)

        // Then
        #expect(next == now.addingTimeInterval(86_400))
    }

    @Test("A slot that cannot be recorded is tried again after the pause, and one that comes sooner is not held up")
    func triesAgainWhatFailed() async throws {
        // Given
        let marker = try fixture.marker("failed")
        let made = Date(timeIntervalSince1970: 1_700_000_000)
        let sut = try await scheduler(
            marker: marker,
            schedules: ["a": "workflow: wf.yaml\nevery: 1h\n".made(at: made)],
            ledgerPath: try fixture.unwritableLedgerPath("ticker")
        )
        let now = made.addingTimeInterval(3_600)

        // When
        let alone = await sut.tick(at: now)
        try await sut.store.create(
            Schedule(id: "b", workflow: "wf.yaml", trigger: .every(Interval(seconds: 3_600)), maker: Principal.administrator),
            at: made.addingTimeInterval(0.5))
        let beside = await sut.tick(at: now)

        // Then
        #expect(alone == now.addingTimeInterval(1))
        #expect(beside == now.addingTimeInterval(0.5))
        #expect(fixture.read(marker).isEmpty)
    }

    // MARK: - Public
    // MARK: - Private
    /// One whose pause is a second.
    private func scheduler(
        marker: URL,
        sleep: Double = 0,
        schedules: [String: String],
        ledgerPath: URL? = nil
    ) async throws -> WorkflowScheduler {
        try await fixture.scheduler(
            workflows: [fixture.markerWorkflow(path: "wf.yaml", marker: marker, tag: "x", sleep: sleep)],
            scheduleYAML: schedules,
            ledgerPath: ledgerPath,
            pauseSeconds: 1
        )
    }
}
