//
//  ScheduleStoreReloadTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/31/26.
//

@testable import Forge
import Foundation
import Testing

/// What is held is what there is, and the files are read as somebody asks for it.
@Suite("ScheduleStoreReload Tests")
struct ScheduleStoreReloadTests {
    // MARK: - Property
    private let temporary = TemporaryDirectory("schedule-reload")
    
    // MARK: - Initializer
    // MARK: - Test
    @Test("Files that nobody touched change nothing, whatever the schedules were made with")
    func untouchedFilesChangeNothing() async throws {
        // Given
        let sut = try await makeStore()
        let moment = Date(timeIntervalSince1970: 1_800_000_000.7654321)
        try await sut.create(
            Schedule(
                id: "a",
                workflow: "wf",
                trigger: .once(fireAt: moment.addingTimeInterval(60), timezone: .utc),
                inputs: ["whole": .double(5), "part": .double(0.5)]
            ),
            at: moment
        )
        try await sut.create(Schedule(id: "b", workflow: "wf", trigger: .every(Interval(seconds: 90))))
        try await sut.setEnabled(id: "b", enabled: false, authorizedWorkflow: "wf")
        let entry = try #require(await sut.lookup("a"))
        
        // When
        let change = await sut.reload(with: DeclaredSchedules())
        
        // Then
        #expect(change.added.isEmpty)
        #expect(change.removed.isEmpty)
        #expect(change.changed.isEmpty)
        #expect(await sut.isKept(entry))
    }
    
    @Test("Each id is told of once, as it was added, removed or changed")
    func tellsWhatChanged() async throws {
        // Given
        let sut = try await makeStore()
        try write("workflow: wf\nevery: 1h\n".made(), as: "gone", of: sut)
        try write("workflow: wf\nevery: 1h\n".made(), as: "off", of: sut)
        try write("workflow: wf\nevery: 1h\n".made(), as: "over", of: sut)
        try write("workflow: wf\nevery: 1h\n".made(), as: "same", of: sut)
        try write("workflow: wf\nevery: 1h\n".made(), as: "torn", of: sut)
        let first = await sut.reload(with: DeclaredSchedules())
        
        // When
        try FileManager.default.removeItem(at: file("gone", of: sut))
        try write("workflow: wf\nevery: 1h\n".made(enabled: false), as: "off", of: sut)
        try write("workflow: [", as: "torn", of: sut)
        try write("workflow: wf\nevery: 1h\n".made(), as: "new", of: sut)
        let second = await sut.reload(with: DeclaredSchedules([declared("over")]))
        
        // Then
        #expect(first.added == ["gone", "off", "over", "same", "torn"])
        #expect(second.added == ["new"])
        #expect(second.removed == ["gone", "torn"])
        #expect(second.changed == ["off", "over"])
        #expect(second.written == ["over"])
    }
    
    @Test("What is asked of one whose file was changed meanwhile is asked of the one that is held")
    func heldOneStandsUntilReload() async throws {
        // Given
        let sut = try await makeStore()
        try await sut.create(Schedule(id: "a", workflow: "wf", trigger: .every(Interval(seconds: 60))))
        try write("workflow: wf\nevery: 1h\n".made(), as: "a", of: sut)
        
        // When
        try await sut.setEnabled(id: "a", enabled: false, authorizedWorkflow: "wf")
        let change = await sut.reload(with: DeclaredSchedules())
        
        // Then
        #expect(await sut.lookup("a")?.schedule.trigger == .every(Interval(seconds: 60)))
        #expect(await sut.lookup("a")?.standing.isEnabled == false)
        #expect(change.changed.isEmpty)
    }
    
    @Test("What was held of a folder that cannot be seen any more stays, and none is made meanwhile")
    func unseenFolderKeepsWhatItHad() async throws {
        // Given
        let sut = try await makeStore()
        let closed = sut.directory.appendingPathComponent("closed")
        try FileManager.default.createDirectory(at: closed, withIntermediateDirectories: true)
        try write("workflow: wf\nevery: 1h\n".made(), as: "closed/a", of: sut)
        await sut.reload(with: DeclaredSchedules())
        let entry = try #require(await sut.lookup("closed/a"))
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: closed.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: closed.path) }
        
        // When
        let change = await sut.reload(with: DeclaredSchedules())
        let snapshot = await sut.snapshot()
        
        // Then
        #expect(change.removed.isEmpty)
        #expect(await sut.isKept(entry))
        #expect(!snapshot.isComplete)
        #expect(snapshot.unusable.map(\.path) == ["<scan>"])
        await #expect(throws: ProtocolError.self) {
            try await sut.create(Schedule(id: "b", workflow: "wf", trigger: .every(Interval(seconds: 60))))
        }
    }
    
    @Test("A file that does not read is told of by what is missing or wrong in it", arguments: [
        ("workflow: wf\nevery: 1h\n", "'maker' required"),
        ("workflow: wf\nevery: 1h\nmaker: [a]\n", "'maker' must be a string"),
        (
            "workflow: wf\nevery: 1h\nconcurrency: often\nmaker: a\n",
            "'concurrency': must be one of queue|skip|replace, given 'often'"
        )
    ])
    func tellsWhatIsWrongInAFile(contents: String, reason: String) async throws {
        // Given
        let sut = try await makeStore()
        try write(contents, as: "a", of: sut)
        
        // When
        await sut.reload(with: DeclaredSchedules())
        
        // Then
        #expect(await sut.snapshot().unusable.map(\.reason) == [reason])
    }
    
    @Test("One whose file is gone already is deleted all the same")
    func deletesWhatIsGone() async throws {
        // Given
        let sut = try await makeStore()
        let schedule = Schedule(id: "a", workflow: "wf", trigger: .every(Interval(seconds: 60)))
        try await sut.create(schedule)
        try FileManager.default.removeItem(at: file("a", of: sut))
        
        // When
        try await sut.delete(id: "a")
        
        // Then
        #expect(await sut.lookup("a") == nil)
        try await sut.create(schedule)
    }
    
    @Test("One that has fired for the only time is deleted while it is the one that did")
    func deletesTheSpentOneAlone() async throws {
        // Given
        let sut = try await makeStore()
        let long = Date(timeIntervalSince1970: 0)
        let schedule = Schedule(id: "a", workflow: "wf", trigger: .once(fireAt: .fixture, timezone: .utc))
        try await sut.create(schedule, at: long)
        let first = try #require(await sut.lookup("a"))
        try await sut.delete(id: "a")
        try await sut.create(schedule, at: long)
        let second = try #require(await sut.lookup("a"))
        
        // Then
        #expect(try await !sut.deleteSpent(first))
        #expect(await sut.isKept(second))
        
        // When
        try write("workflow: wf\nevery: 1h\n".made(), as: "a", of: sut)
        await sut.reload(with: DeclaredSchedules())
        
        // Then
        #expect(try await !sut.deleteSpent(second))
        #expect(await sut.lookup("a") != nil)
    }
    
    // MARK: - Public
    // MARK: - Private
    private func makeStore() async throws -> ScheduleStore {
        let folder = try temporary.make("state-\(UUID().uuidString.prefix(8))")
        let schedules = folder.appendingPathComponent("schedule")
        try FileManager.default.createDirectory(at: schedules, withIntermediateDirectories: true)
        
        return await ScheduleStore.started(
            directory: schedules,
            standingFile: folder.appendingPathComponent("schedule-standing.json")
        )
    }
    
    private func file(_ id: String, of store: ScheduleStore) -> URL {
        store.directory.appendingPathComponent("\(id).yaml")
    }
    
    private func write(_ text: String, as id: String, of store: ScheduleStore) throws {
        try text.write(to: file(id, of: store), atomically: true, encoding: .utf8)
    }
    
    private func declared(_ name: String) -> DeclaredSchedule {
        DeclaredSchedule(
            schedule: Schedule(
                id: name,
                workflow: "x.yaml",
                trigger: .every(Interval(seconds: 60)),
                maker: Principal.administrator
            ),
            file: URL(fileURLWithPath: "/settings.toml"),
            package: nil
        )
    }
}
