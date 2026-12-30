//
//  ScheduleListTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/24/26.
//

import Foundation
import Testing
@testable import Forge

@Suite("ScheduleList Tests")
struct ScheduleListTests {
    // MARK: - Property
    private let temporary = TemporaryDirectory("schedulelist")

    // MARK: - Initializer
    // MARK: - Test
    @Test("A schedule that never fired is next due an interval after its creation, at every call")
    func nextFireCountsFromCreation() async throws {
        // Given
        let directory = try temporary.make("schedule")
        let created = Date(timeIntervalSince1970: (Date().timeIntervalSince1970 - 600).rounded())
        let file = directory.appendingPathComponent("hourly.yaml")
        try "workflow: a.yaml\nevery: 1h\n".made(enabled: false, at: created).write(to: file, atomically: true, encoding: .utf8)
        let sut = ScheduleListMethod(
            store: await ScheduleStore.started(directory: directory, standingFile: try temporary.file("standing.json")),
            ledger: FireLedger(path: try temporary.file("ledger.json"))
        )

        // When
        let row = try await self.row(of: "hourly", in: sut)

        // Then
        #expect(row["next_fire_at"] == .string(ISO8601.string(created.addingTimeInterval(3_600))))
        #expect(row["workflow"] == "a.yaml")
        #expect(row["trigger"] == ["every": "1h"])
        #expect(row["concurrency"] == "queue")
        #expect(row["enabled"] == false)
        #expect(row["source"] == "hourly.yaml")
        #expect(row["last_attempt_at"] == nil)
    }

    @Test("A schedule that fired is next due after its last slot, and a denied one is flagged")
    func aFiredScheduleShowsItsLastSlot() async throws {
        // Given
        let directory = try temporary.make("schedule")
        try "workflow: a.yaml\nevery: 1h\n".made().write(
            to: directory.appendingPathComponent("hourly.yaml"), atomically: true, encoding: .utf8)
        let ledger = FireLedger(path: try temporary.file("ledger.json"))
        let slot = Date(timeIntervalSince1970: 1_800_000_000)
        try await ledger.recordAttempt(of: "hourly", slot: slot)
        await ledger.close("hourly", slot: slot, .denied(reason: "policy_denied"))
        let sut = ScheduleListMethod(
            store: await ScheduleStore.started(directory: directory, standingFile: try temporary.file("standing.json")),
            ledger: ledger
        )

        // When
        let row = try await self.row(of: "hourly", in: sut)
        let flags = try await sut.handle(request)["flags"]?.arrayValue

        // Then
        #expect(row["next_fire_at"] == .string(ISO8601.string(slot.addingTimeInterval(3_600))))
        #expect(row["last_outcome"] == "denied")
        #expect(row["reason"] == "policy_denied")
        #expect(flags?.first?["kind"] == "schedule_denied")
        #expect(flags?.first?["schedule_id"] == "hourly")
    }

    @Test("A schedule enabled again is next due an interval after it was enabled")
    func nextFireCountsFromEnabling() async throws {
        // Given
        let directory = try temporary.make("schedule")
        let file = directory.appendingPathComponent("hourly.yaml")
        try "workflow: a.yaml\nevery: 1h\n".made(enabled: false, at: Date().addingTimeInterval(-5_400))
            .write(to: file, atomically: true, encoding: .utf8)
        let store = await ScheduleStore.started(directory: directory, standingFile: try temporary.file("standing.json"))
        let sut = ScheduleListMethod(store: store, ledger: FireLedger(path: try temporary.file("ledger.json")))
        let before = Date()

        // When
        try await store.setEnabled(id: "hourly", enabled: true, authorizedWorkflow: "a.yaml")
        let row = try await self.row(of: "hourly", in: sut)

        // Then
        let next = try #require(row["next_fire_at"]?.stringValue.flatMap(ISO8601.parse))
        #expect(next.timeIntervalSince(before) > 3_598)
        #expect(next.timeIntervalSince(before) < 3_660)
    }

    // MARK: - Public
    // MARK: - Private
    private var request: RPCRequest { RPCRequest(id: "l", method: "schedule.list", params: [:]) }

    private func row(of id: String, in sut: ScheduleListMethod) async throws -> JSONValue {
        let rows = try await sut.handle(request)["schedules"]?.arrayValue

        return try #require(rows?.first { row in row["id"] == .string(id) })
    }
}
