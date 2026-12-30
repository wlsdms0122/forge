//
//  ScheduleStoreEnabledTests.swift
//  ForgeTests
//
//  Created by JSilver on 8/8/26.
//

import Foundation
import Testing
@testable import Forge

/// Whether a schedule that was made fires, and since when it counts, is in its file with the rest of it.
@Suite("ScheduleStoreEnabled Tests")
struct ScheduleStoreEnabledTests {
    // MARK: - Property
    private let temporary = TemporaryDirectory("schedule-enabled")
    
    // MARK: - Initializer
    // MARK: - Test
    @Test("Disabling one leaves all else of it as it was, past the end of the daemon")
    func disablingChangesNothingElse() async throws {
        // Given
        let sut = try makeStore()
        let schedule = Schedule(
            id: "tog",
            workflow: Workflow.inlineSigil,
            trigger: .every(Interval(seconds: 90)),
            concurrency: .skip,
            inputs: ["at_time": "09:20", "window": "09:20:00", "limit": 5, "ratio": 0.5, "is": true, "none": .null],
            spec: ["body": []]
        )
        try await sut.create(schedule)
        let before = try #require(await sut.lookup("tog"))
        
        // When
        try await sut.setEnabled(id: "tog", enabled: false, authorizedWorkflow: Workflow.inlineSigil)
        let after = try #require(await restarted(sut).lookup("tog"))
        
        // Then
        #expect(before.schedule == schedule)
        #expect(after.schedule == schedule)
        #expect(after.standing == before.standing.enabled(false, at: .now))
    }
    
    @Test("Enabled again it counts from then, and one that is enabled already as before")
    func enablingCountsAnew() async throws {
        // Given
        let sut = try makeStore()
        let long = Date(timeIntervalSince1970: 1_000)
        try await sut.create(Schedule(id: "a", workflow: "wf", trigger: .every(Interval(seconds: 60))), at: long)
        
        // When
        try await sut.setEnabled(id: "a", enabled: true, authorizedWorkflow: "wf")
        let still = try #require(await sut.lookup("a")).standing
        try await sut.setEnabled(id: "a", enabled: false, authorizedWorkflow: "wf")
        try await sut.setEnabled(id: "a", enabled: true, authorizedWorkflow: "wf")
        let again = try #require(await sut.lookup("a")).standing
        
        // Then
        #expect(still.countsFrom == long)
        #expect(again.countsFrom > long)
        #expect(again.createdAt == long)
    }
    
    @Test("One whose file cannot be written stays as it was")
    func whatCannotBeKeptIsRefused() async throws {
        // Given
        let sut = try makeStore()
        try await sut.create(Schedule(id: "a", workflow: "wf", trigger: .every(Interval(seconds: 60))))
        let directory = await sut.directory
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: directory.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory.path) }
        
        // When
        await #expect(throws: (any Error).self) {
            try await sut.setEnabled(id: "a", enabled: false, authorizedWorkflow: "wf")
        }
        
        // Then
        #expect(await sut.lookup("a")?.standing.isEnabled == true)
    }
    
    @Test("A trigger that was changed in the file counts from when that was read, and once")
    func triggerChangedByHandCountsAnew() async throws {
        // Given
        let sut = try makeStore()
        let long = Date(timeIntervalSince1970: 1_000)
        try await sut.create(Schedule(id: "a", workflow: "wf", trigger: .every(Interval(seconds: 60))), at: long)
        let file = await sut.directory.appendingPathComponent("a.yaml")
        let text = try String(contentsOf: file, encoding: .utf8)
        // The trigger it counts by is there as well, further in.
        let changed = text.replacingOccurrences(of: "\n\"every\": \"1m\"", with: "\n\"every\": \"2m\"")
        try #require(changed != text)
        
        // When
        try changed.write(to: file, atomically: true, encoding: .utf8)
        await sut.reload(with: DeclaredSchedules())
        let read = try #require(await sut.lookup("a"))
        let again = try #require(await restarted(sut).lookup("a"))
        
        // Then
        #expect(read.schedule.trigger == .every(Interval(seconds: 120)))
        #expect(read.standing.countsFrom > long)
        #expect(read.standing.countsBy == read.schedule.trigger)
        #expect(read.standing.createdAt == long)
        #expect(ISO8601.preciseString(again.standing.countsFrom).prefix(23) == ISO8601.preciseString(read.standing.countsFrom).prefix(23))
    }
    
    @Test("A trigger that was changed counts anew though that cannot be written")
    func triggerChangedCountsAnewUnwritten() async throws {
        // Given
        let sut = try makeStore()
        let long = Date(timeIntervalSince1970: 1_000)
        let directory = await sut.directory
        try "workflow: wf\nevery: 1m\n".made(at: long)
            .replacingOccurrences(of: "\nevery: 1m", with: "\nevery: 2m")
            .write(to: directory.appendingPathComponent("a.yaml"), atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: directory.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory.path) }
        
        // When
        await sut.reload(with: DeclaredSchedules())
        let read = try #require(await sut.lookup("a"))
        
        // Then
        #expect(read.standing.countsFrom > long)
    }
    
    @Test("What is asked of one whose workflow is another by then is refused")
    func anotherWorkflowIsRefused() async throws {
        // Given
        let sut = try makeStore()
        try await sut.create(Schedule(id: "tc", workflow: "victim", trigger: .every(Interval(seconds: 60))))
        
        // When
        await #expect(throws: ProtocolError.self) {
            try await sut.setEnabled(id: "tc", enabled: false, authorizedWorkflow: "attacker-owned")
        }
        await #expect(throws: ProtocolError.self) {
            try await sut.delete(id: "tc", authorizedWorkflow: "attacker-owned")
        }
        
        // Then
        #expect(await sut.lookup("tc")?.standing.isEnabled == true)
    }
    
    // MARK: - Public
    // MARK: - Private
    private func makeStore() throws -> ScheduleStore {
        ScheduleStore(directory: try temporary.make("schedule"), standingFile: try temporary.file("standing.json"))
    }
    
    /// The store of a daemon that is started again.
    private func restarted(_ store: ScheduleStore) async -> ScheduleStore {
        await ScheduleStore.started(directory: store.directory, standingFile: store.standingFile)
    }
}
