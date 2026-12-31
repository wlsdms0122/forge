//
//  ScheduleStoreDeclareTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/30/26.
//

@testable import Forge
import Foundation
import Testing

/// What the cases of the specification do not hold of the schedules that files of settings write.
@Suite("ScheduleStoreDeclare Tests")
struct ScheduleStoreDeclareTests {
    // MARK: - Property
    private let temporary = TemporaryDirectory("schedule-declare")
    
    // MARK: - Initializer
    // MARK: - Test
    @Test("what is kept of one waits until its package is read and writes it no more", arguments: [
        (DeclaredSchedules([], skipped: ["tool:a"], packages: ["tool"]), false),
        (DeclaredSchedules([], packages: ["other"]), false),
        (DeclaredSchedules([], packages: ["tool"]), true)
    ])
    func standingOutlivesATableThatDoesNotRead(meanwhile: DeclaredSchedules, isForgotten: Bool) async throws {
        // Given
        let sut = try makeStore()
        await sut.declare(DeclaredSchedules([declared("a")]))
        try await sut.setEnabled(id: "tool:a", enabled: false, authorizedWorkflow: "tool:x.yaml")
        
        // When
        let gone = await sut.declare(meanwhile)
        let back = await sut.declare(DeclaredSchedules([declared("a")]))
        
        // Then
        #expect(await sut.lookup("tool:a")?.enabled == isForgotten)
        #expect(gone.changed == ["tool:a"])
        #expect(gone.renewed == (isForgotten ? ["tool:a"] : []))
        #expect(back.renewed == (isForgotten ? ["tool:a"] : []))
    }
    
    @Test("the same tables read again change nothing")
    func sameTablesChangeNothing() async throws {
        // Given
        let sut = try makeStore()
        await sut.declare(DeclaredSchedules([declared("a"), declared("b")]))
        
        // When
        let again = await sut.declare(DeclaredSchedules([declared("a"), declared("b", every: 120)]))
        
        // Then
        #expect(again.changed == ["tool:b"])
        #expect(again.renewed.isEmpty)
    }
    
    @Test("a file of what is kept that does not read leaves each schedule there and enabled")
    func standingsThatDoNotRead() async throws {
        // Given
        let folder = try temporary.make("broken")
        try "[".write(to: folder.appendingPathComponent("schedule-standing.json"), atomically: true, encoding: .utf8)
        let sut = ScheduleStore(
            directory: folder.appendingPathComponent("schedule"),
            enabledFile: folder.appendingPathComponent("schedule-enabled.json")
        )
        
        // When
        await sut.declare(DeclaredSchedules([declared("a")]))
        
        // Then
        #expect(await sut.lookup("tool:a")?.enabled == true)
    }
    
    @Test("one that was made is back as the table of its id is skipped, and counts from then", arguments: [true, false])
    func madeOneIsBackAsTheTableIsSkipped(isEnabled: Bool) async throws {
        // Given
        let sut = try makeStore()
        try await sut.create(Schedule(id: "a", workflow: "made.yaml", trigger: .every(Interval(seconds: 60))))
        try await sut.setEnabled(id: "a", enabled: isEnabled, authorizedWorkflow: "made.yaml")
        await sut.declare(DeclaredSchedules([declared("A", in: nil)]))
        let moment = Date()
        
        // When
        let skipped = await sut.declare(DeclaredSchedules([], skipped: ["A"]))
        let back = try #require(await sut.reload().entries.first)
        let again = await sut.declare(DeclaredSchedules([declared("A", in: nil)]))
        
        // Then
        #expect(back.schedule.workflow == "made.yaml")
        #expect(back.schedule.enabled == isEnabled)
        #expect((back.enabledAt.map { since in since >= moment } ?? false) == isEnabled)
        #expect(skipped.renewed == ["A"])
        #expect(again.renewed == ["A"])
    }
    
    @Test("one whose name is written in letters of another case is disabled as it was, and counts from then", arguments: [
        true,
        false
    ])
    func respelledNameCountsAnew(isEnabled: Bool) async throws {
        // Given
        let sut = try makeStore()
        await sut.declare(DeclaredSchedules([declared("Morning", in: nil)]))
        try await sut.setEnabled(id: "Morning", enabled: isEnabled, authorizedWorkflow: "x.yaml")
        let moment = Date()
        
        // When
        let respelled = await sut.declare(DeclaredSchedules([declared("morning", in: nil)]))
        let entry = try #require(await sut.reload().entries.first)
        
        // Then
        #expect(entry.schedule.enabled == isEnabled)
        #expect(entry.mtime >= moment)
        #expect(entry.enabledAt == nil)
        #expect(respelled.renewed == ["Morning", "morning"])
    }
    
    @Test("two whose packages differ in the case of letters alone keep each its own")
    func packagesOfOneSpellingKeepTheirOwn() async throws {
        // Given
        let sut = try makeStore()
        let both = DeclaredSchedules([declared("a"), declared("a", in: "Tool")])
        await sut.declare(both)
        try await sut.setEnabled(id: "Tool:a", enabled: false, authorizedWorkflow: "Tool:x.yaml")
        
        // When
        let again = await sut.declare(both)
        
        // Then
        #expect(await sut.lookup("tool:a")?.enabled == true)
        #expect(await sut.lookup("Tool:a")?.enabled == false)
        #expect(again.renewed.isEmpty)
    }
    
    // MARK: - Public
    // MARK: - Private
    private func makeStore() throws -> ScheduleStore {
        let folder = try temporary.make("state-\(UUID().uuidString.prefix(8))")
        
        return ScheduleStore(
            directory: folder.appendingPathComponent("schedule"),
            enabledFile: folder.appendingPathComponent("schedule-enabled.json")
        )
    }
    
    private func declared(_ name: String, in package: String? = "tool", every seconds: Int = 60) -> DeclaredSchedule {
        let prefix = package.map { package in "\(package):" } ?? ""
        
        return DeclaredSchedule(
            schedule: Schedule(
                id: "\(prefix)\(name)",
                workflow: "\(prefix)x.yaml",
                trigger: .every(Interval(seconds: seconds)),
                maker: Principal.administrator
            ),
            file: URL(fileURLWithPath: "/settings.toml"),
            package: package
        )
    }
}
