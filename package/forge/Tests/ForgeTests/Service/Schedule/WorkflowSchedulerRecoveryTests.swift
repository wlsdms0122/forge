//
//  WorkflowSchedulerRecoveryTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/24/26.
//

import Foundation
import Testing
@testable import Forge

@Suite("WorkflowSchedulerRecovery Tests")
struct WorkflowSchedulerRecoveryTests {
    // MARK: - Property
    private let fixture = SchedulerFixture("scheduler-recovery")

    // MARK: - Initializer
    // MARK: - Test
    @Test("A once whose daemon died before its attempt closed stays with an unknown outcome and does not fire again")
    func onceOfUnknownOutcomeIsRetained() async throws {
        // Given
        let marker = try fixture.marker("unknown")
        let ledgerPath = try fixture.temporary.file("unknown.json")
        let attempt = ["attempted_at": "2019-12-31T15:00:00Z", "outcome": "pending"]
        try JSONEncoder().encode(["o": attempt]).write(to: ledgerPath)
        let sut = try await fixture.scheduler(
            workflows: [fixture.markerWorkflow(path: "wf.yaml", marker: marker, tag: "1", sleep: 0)],
            scheduleYAML: ["o": "workflow: wf.yaml\nonce: \"2020-01-01 00:00:00\"\ntimezone: Asia/Seoul\n"],
            ledgerPath: ledgerPath
        )

        // When
        await sut.tickOnce()
        try await Task.sleep(for: .milliseconds(300))

        // Then
        let file = fixture.temporary.url.appendingPathComponent("schedule/o.yaml")
        #expect(FileManager.default.fileExists(atPath: file.path))
        #expect(await sut.ledger.snapshot()["o"]?.state == .unknown)
        #expect(fixture.read(marker) == "")
    }

    // MARK: - Public
    // MARK: - Private
}
