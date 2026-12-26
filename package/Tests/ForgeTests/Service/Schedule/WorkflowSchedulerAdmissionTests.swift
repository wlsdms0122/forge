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
            origin: .manual,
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
    
    // MARK: - Public
    // MARK: - Private
}
