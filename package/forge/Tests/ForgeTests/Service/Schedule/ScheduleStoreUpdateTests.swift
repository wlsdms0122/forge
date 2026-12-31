//
//  ScheduleStoreUpdateTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/31/26.
//

import Foundation
import Testing
@testable import Forge

@Suite("ScheduleStoreUpdate Tests")
struct ScheduleStoreUpdateTests {
    // MARK: - Property
    private let fixture = SchedulerFixture("schedule-update")
    private let made = Date(timeIntervalSince1970: 1_000)
    private let changed = Date(timeIntervalSince1970: 5_000)
    
    // MARK: - Initializer
    // MARK: - Test
    @Test(
        "It counts from the change where its trigger is another, and as before where not",
        arguments: [
            (ScheduleFields(trigger: .every(Interval(seconds: 120))), true),
            (ScheduleFields(trigger: .every(Interval(seconds: 60))), false),
            (ScheduleFields(concurrency: .replace, inputs: ["a": 2]), false)
        ]
    )
    func countsFromAnotherTrigger(fields: ScheduleFields, isAnew: Bool) async throws {
        // Given
        let sut = try await store(["a"])
        let before = try #require(await sut.lookup("a"))
        
        // When
        let answered = try await sut.update(
            id: "a", with: fields, by: Principal.administrator, at: changed, authorizedWorkflow: "wf.yaml")
        let after = try #require(await sut.lookup("a"))
        let change = await sut.reload(with: DeclaredSchedules())
        
        // Then
        #expect(after.schedule == before.schedule.changed(with: fields, by: Principal.administrator))
        #expect(after.schedule == answered)
        #expect(after.standing.countsFrom == (isAnew ? changed : made))
        #expect(after.standing.createdAt == made)
        #expect(after.number == before.number)
        #expect(change.changed.isEmpty, "the file has what is held")
        #expect(await sut.lookup("a")?.standing == after.standing)
    }
    
    @Test("Disabled it stays so")
    func staysDisabled() async throws {
        // Given
        let sut = try await store(["a"])
        try await sut.setEnabled(id: "a", enabled: false, authorizedWorkflow: "wf.yaml")
        
        // When
        _ = try await sut.update(
            id: "a",
            with: ScheduleFields(trigger: .every(Interval(seconds: 120))),
            by: Principal.administrator,
            at: changed,
            authorizedWorkflow: "wf.yaml")
        
        // Then
        #expect(await sut.lookup("a")?.standing.isEnabled == false)
    }
    
    @Test("One that cannot be written stays as it was")
    func aFailedWriteChangesNothing() async throws {
        // Given
        let sut = try await store(["a"])
        let before = try #require(await sut.lookup("a"))
        try FileManager.default.removeItem(at: sut.directory)
        
        // When
        await #expect(throws: (any Error).self) {
            try await sut.update(
                id: "a",
                with: ScheduleFields(inputs: ["a": 2]),
                by: Principal.administrator,
                at: changed,
                authorizedWorkflow: "wf.yaml")
        }
        
        // Then
        #expect(await sut.lookup("a")?.schedule == before.schedule)
    }
    
    @Test("A slot that has come runs with what it had, and the next with what was given")
    func aSlotThatHasComeIsNotChanged() async throws {
        // Given
        let marker = try fixture.marker("come")
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let workflow = SchedulerFixture.WorkflowFixture(
            path: "say.yaml",
            yaml: """
            parameters: [ word: String ]
            failing: [nonzero_exit, timeout]
            body:
              - value: { call: { procedure: shell, arguments: { command: ["/bin/sh", "-c", "printf \\"$0\\" >> '\(marker.path)'; sleep 1", { ref: word } ] } } }
            """)
        let sut = try await fixture.scheduler(
            workflows: [workflow],
            scheduleYAML: ["a": "workflow: say.yaml\nevery: 1h\ninputs: { word: x }\n".made(at: start)])
        await sut.tick(at: start.addingTimeInterval(3_600))
        await sut.tick(at: start.addingTimeInterval(7_200))
        
        // When
        _ = try await sut.update(
            id: "a",
            with: ScheduleFields(trigger: .every(Interval(seconds: 60)), inputs: ["word": "y"]),
            by: Principal.administrator,
            at: start.addingTimeInterval(7_201),
            authorizedWorkflow: "say.yaml")
        let next = await sut.tick(at: start.addingTimeInterval(7_202))
        await sut.tick(at: start.addingTimeInterval(7_261))
        await sut.drain()
        
        // Then
        #expect(next == start.addingTimeInterval(7_261))
        #expect(fixture.read(marker) == "xxy")
    }
    
    // MARK: - Public
    // MARK: - Private
    /// One of these ids, made long ago by an admin to fire each minute.
    private func store(_ ids: [String]) async throws -> ScheduleStore {
        let store = try await fixture.scheduleStore(directory: fixture.temporary.make("schedule"))
        
        for id in ids {
            try await store.create(
                Schedule(
                    id: id,
                    workflow: "wf.yaml",
                    trigger: .every(Interval(seconds: 60)),
                    inputs: ["a": 1],
                    maker: Principal.administrator),
                at: made)
        }
        
        return store
    }
}
