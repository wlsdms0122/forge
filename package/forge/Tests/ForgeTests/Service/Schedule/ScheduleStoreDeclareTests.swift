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
        await sut.reload(with: DeclaredSchedules([declared("a")]))
        try await sut.setEnabled(id: "tool:a", enabled: false, authorizedWorkflow: "tool:x.yaml")
        
        // When
        let gone = await sut.reload(with: meanwhile)
        let back = await sut.reload(with: DeclaredSchedules([declared("a")]))
        
        // Then
        #expect(await sut.lookup("tool:a")?.standing.isEnabled == isForgotten)
        #expect(gone.written == ["tool:a"])
        #expect(gone.renewed == (isForgotten ? ["tool:a"] : []))
        #expect(back.renewed == (isForgotten ? ["tool:a"] : []))
    }
    
    @Test("the same tables read again change nothing")
    func sameTablesChangeNothing() async throws {
        // Given
        let sut = try makeStore()
        await sut.reload(with: DeclaredSchedules([declared("a"), declared("b")]))
        
        // When
        let again = await sut.reload(with: DeclaredSchedules([declared("a"), declared("b", every: 120)]))
        
        // Then
        #expect(again.written == ["tool:b"])
        #expect(again.renewed.isEmpty)
    }
    
    @Test("a file of what is kept that does not read leaves each schedule there and enabled")
    func standingsThatDoNotRead() async throws {
        // Given
        let folder = try temporary.make("broken")
        try "[".write(to: folder.appendingPathComponent("schedule-standing.json"), atomically: true, encoding: .utf8)
        let sut = ScheduleStore(
            directory: folder.appendingPathComponent("schedule"),
            standingFile: folder.appendingPathComponent("schedule-standing.json")
        )
        
        // When
        await sut.reload(with: DeclaredSchedules([declared("a")]))
        
        // Then
        #expect(await sut.lookup("tool:a")?.standing.isEnabled == true)
    }
    
    @Test("what could not be written of them is written once it can be")
    func unsavedStandingsAreSavedLater() async throws {
        // Given
        let folder = try temporary.make("unsaved")
        let file = folder.appendingPathComponent("schedule-standing.json")
        let sut = ScheduleStore(directory: folder.appendingPathComponent("schedule"), standingFile: file)
        try FileManager.default.createDirectory(at: file.appendingPathComponent("in-the-way"), withIntermediateDirectories: true)
        await sut.reload(with: DeclaredSchedules([declared("a")]))
        try FileManager.default.removeItem(at: file)
        
        // When
        await sut.reload(with: DeclaredSchedules([declared("a")]))
        
        // Then
        #expect(try String(contentsOf: file, encoding: .utf8).contains("\"tool:a\""))
    }
    
    @Test("one that was made is back as the table of its id is skipped, and counts from then", arguments: [true, false])
    func madeOneIsBackAsTheTableIsSkipped(isEnabled: Bool) async throws {
        // Given
        let sut = try makeStore()
        try await sut.create(Schedule(id: "a", workflow: "made.yaml", trigger: .every(Interval(seconds: 60))))
        try await sut.setEnabled(id: "a", enabled: isEnabled, authorizedWorkflow: "made.yaml")
        await sut.reload(with: DeclaredSchedules([declared("A", in: nil)]))
        let moment = try #require(ISO8601.parse(ISO8601.preciseString(Date())))
        
        // When
        let skipped = await sut.reload(with: DeclaredSchedules([], skipped: ["A"]))
        let back = try #require(await sut.snapshot().entries.first)
        let again = await sut.reload(with: DeclaredSchedules([declared("A", in: nil)]))
        
        // Then
        #expect(back.schedule.workflow == "made.yaml")
        #expect(back.standing.isEnabled == isEnabled)
        #expect(back.standing.countsFrom >= moment)
        #expect(back.standing.createdAt < moment)
        #expect(skipped.renewed == ["A"])
        #expect(again.renewed == ["A"])
    }
    
    @Test("one whose name is written in letters of another case is the schedule it was")
    func respelledNameIsTheSame() async throws {
        // Given
        let sut = try makeStore()
        await sut.reload(with: DeclaredSchedules([declared("Morning", in: nil)]))
        try await sut.setEnabled(id: "Morning", enabled: false, authorizedWorkflow: "x.yaml")
        let before = try #require(await sut.snapshot().entries.first)
        
        // When
        let respelled = await sut.reload(with: DeclaredSchedules([declared("morning", in: nil)]))
        let entry = try #require(await sut.snapshot().entries.first)
        
        // Then
        #expect(entry.schedule.id == "morning")
        #expect(entry.standing == before.standing)
        #expect(respelled.written == ["Morning", "morning"])
        #expect(respelled.renewed.isEmpty)
    }
    
    @Test("two whose packages differ in the case of letters alone keep each its own")
    func packagesOfOneSpellingKeepTheirOwn() async throws {
        // Given
        let sut = try makeStore()
        let both = DeclaredSchedules([declared("a"), declared("a", in: "Tool")])
        await sut.reload(with: both)
        try await sut.setEnabled(id: "Tool:a", enabled: false, authorizedWorkflow: "Tool:x.yaml")
        
        // When
        let again = await sut.reload(with: both)
        
        // Then
        #expect(await sut.lookup("tool:a")?.standing.isEnabled == true)
        #expect(await sut.lookup("Tool:a")?.standing.isEnabled == false)
        #expect(again.renewed.isEmpty)
    }
    
    // MARK: - Public
    // MARK: - Private
    private func makeStore() throws -> ScheduleStore {
        let folder = try temporary.make("state-\(UUID().uuidString.prefix(8))")
        
        return ScheduleStore(
            directory: folder.appendingPathComponent("schedule"),
            standingFile: folder.appendingPathComponent("schedule-standing.json")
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
