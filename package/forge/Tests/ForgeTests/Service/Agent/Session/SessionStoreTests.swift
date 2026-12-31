//
//  SessionStoreTests.swift
//  ForgeTests
//
//  Created by JSilver on 11/22/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("SessionStore Tests")
struct SessionStoreTests {
    // MARK: - Property
    private let temporary = TemporaryDirectory("sessionstore")
    
    // MARK: - Initializer
    // MARK: - Test
    @Test("a record written under a path name reads back under that name")
    func recordReadsBackUnderItsName() async throws {
        // Given
        let sut = SessionStore(directory: try temporary.make("roundtrip"))
        let record = Self.record(turns: 3)
        
        // When
        try await sut.write(record, for: try SessionName("slack/c123/1700000000.000100"))
        
        // Then
        #expect(try await sut.record(try SessionName("slack/c123/1700000000.000100")) == record)
        #expect(try await sut.record(try SessionName("slack/c123")) == nil)
        #expect(await sut.all().map(\.name.rawValue) == ["slack/c123/1700000000.000100"])
    }
    
    @Test("a record outlives the store that wrote it")
    func recordOutlivesTheStore() async throws {
        // Given
        let directory = try temporary.make("restart")
        let record = Self.record(turns: 1)
        
        try await SessionStore(directory: directory).write(record, for: try SessionName("review/survey"))
        
        // When
        let sut = SessionStore(directory: directory)
        
        // Then
        #expect(try await sut.record(try SessionName("review/survey")) == record)
    }
    
    @Test("a directory reached through a link lists its sessions by the same names")
    func linkedDirectoryListsTheSameNames() async throws {
        // Given
        let directory = try temporary.make("target")
        let link = temporary.url.appendingPathComponent("link-\(UUID().uuidString)")
        
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: directory)
        
        let sut = SessionStore(directory: link)
        
        // When
        try await sut.write(Self.record(turns: 1), for: try SessionName("slack/c1/t1"))
        
        // Then
        #expect(await sut.all().map(\.name.rawValue) == ["slack/c1/t1"])
    }
    
    @Test(
        "a name that is not path components of safe characters is refused",
        arguments: ["", "/lead", "trail/", "a//b", "../up", ".hidden", "a/.b", "sp ace", "a\\b", "café", "a.json/b", "a.json", "a.JSON/b"]
    )
    func unsafeNameIsRefused(name: String) {
        // Given
        
        // When
        
        // Then
        #expect(throws: SessionStoreError.self) {
            _ = try SessionName(name)
        }
    }
    
    @Test("a component as long as a record's file name can be is kept, and a longer one is refused")
    func longestComponentIsKept() async throws {
        // Given
        let sut = SessionStore(directory: try temporary.make("long"))
        let component = String(repeating: "a", count: 250)
        let name = try SessionName("\(component)/\(component)")
        
        // When
        try await sut.write(Self.record(turns: 1), for: name)
        
        // Then
        #expect(await sut.all().map(\.name) == [name])
        #expect(throws: SessionStoreError.self) { _ = try SessionName("\(component)a") }
        #expect(throws: SessionStoreError.self) { _ = try SessionName("\(component)a/b") }
    }
    
    @Test("delete removes the record and the directories its name alone used")
    func deleteRemovesRecordAndEmptyDirectories() async throws {
        // Given
        let directory = try temporary.make("delete")
        let sut = SessionStore(directory: directory)
        
        try await sut.write(Self.record(turns: 1), for: try SessionName("slack/c1/t1"))
        try await sut.write(Self.record(turns: 1), for: try SessionName("slack/c2/t2"))
        
        // When
        try await sut.delete(try SessionName("slack/c1/t1"))
        
        // Then
        #expect(await sut.all().map(\.name.rawValue) == ["slack/c2/t2"])
        #expect(!FileManager.default.fileExists(atPath: directory.appendingPathComponent("slack/c1").path))
        #expect(FileManager.default.fileExists(atPath: directory.appendingPathComponent("slack/c2").path))
    }
    
    @Test("delete refuses a held session and a name with no record")
    func deleteRefusesHeldAndMissing() async throws {
        // Given
        let sut = SessionStore(directory: try temporary.make("held"))
        
        try await sut.write(Self.record(turns: 1), for: try SessionName("kept"))
        try await sut.acquire(try SessionName("kept"), as: .invoke(runID: nil))
        
        // When
        
        // Then
        await #expect(throws: SessionStoreError.self) { try await sut.delete(try SessionName("kept")) }
        await #expect(throws: SessionStoreError.self) { try await sut.delete(try SessionName("absent")) }
        
        await sut.release(try SessionName("kept"))
        try await sut.delete(try SessionName("kept"))
        
        #expect(try await sut.record(try SessionName("kept")) == nil)
    }
    
    @Test("spellings that differ only in case are one name")
    func spellingsDifferingInCaseAreOneName() throws {
        // Given
        
        // When
        
        // Then
        #expect(try SessionName("Slack/C1") == SessionName("slack/c1"))
        #expect(try SessionName("Slack/C1").rawValue == "slack/c1")
    }
    
    @Test("those who wait for a held name take it in the order they came")
    func waitersEnterInOrder() async throws {
        // Given
        let sut = SessionStore(directory: try temporary.make("line"))
        let order = OrderedCollector<Int>()
        
        try await sut.write(Self.record(turns: 1), for: try SessionName("line"))
        try await sut.acquire(try SessionName("line"), as: .invoke(runID: nil))
        
        // When
        var waiters: [Task<Void, Error>] = []
        
        for index in 1...3 {
            waiters.append(
                Task {
                    try await sut.acquire(try SessionName("line"), as: .invoke(runID: nil))
                    order.append(index)
                    await sut.release(try SessionName("line"))
                }
            )
            
            // Each waiter is in the line before the next one comes.
            while try await sut.entry(try SessionName("line")).waiting < index { await Task.yield() }
        }
        
        await sut.release(try SessionName("line"))
        
        for waiter in waiters { try await waiter.value }
        
        // Then
        #expect(order.elements == [1, 2, 3])
        #expect(try await sut.entry(try SessionName("line")).holder == nil)
    }
    
    @Test("the holder of a name is whoever the line let in last")
    func holderIsWhoTheLineLetInLast() async throws {
        // Given
        let sut = SessionStore(directory: try temporary.make("holder"))
        let name = try SessionName("line")
        
        try await sut.write(Self.record(turns: 1), for: name)
        try await sut.acquire(name, as: .invoke(runID: "wf-1"))
        
        let waiter = Task { try await sut.acquire(name, as: .hold(pid: 42, command: "claude --resume S-1")) }
        
        while try await sut.entry(name).waiting < 1 { await Task.yield() }
        
        #expect(try await sut.entry(name).holder == .invoke(runID: "wf-1"))
        
        // When
        await sut.release(name)
        try await waiter.value
        
        // Then
        #expect(try await sut.entry(name).holder == .hold(pid: 42, command: "claude --resume S-1"))
        #expect(try await sut.entry(name).waiting == 0)
        
        await sut.release(name)
        
        #expect(try await sut.entry(name).holder == nil)
    }
    
    @Test("a waiter that is cancelled leaves the line, and the name still passes on")
    func cancelledWaiterLeavesTheLine() async throws {
        // Given
        let sut = SessionStore(directory: try temporary.make("cancel"))
        
        try await sut.write(Self.record(turns: 1), for: try SessionName("line"))
        try await sut.acquire(try SessionName("line"), as: .invoke(runID: nil))
        
        let abandoned = Task { try await sut.acquire(try SessionName("line"), as: .invoke(runID: nil)) }
        
        while try await sut.entry(try SessionName("line")).waiting < 1 { await Task.yield() }
        
        // When
        abandoned.cancel()
        
        // Then
        await #expect(throws: CancellationError.self) { try await abandoned.value }
        #expect(try await sut.entry(try SessionName("line")).waiting == 0)
        
        await sut.release(try SessionName("line"))
        try await sut.acquire(try SessionName("line"), as: .invoke(runID: nil))
        await sut.release(try SessionName("line"))
    }
    
    @Test("expiry drops the sessions last used before the moment, and no held session")
    func expiryDropsSessionsLastUsedBeforeTheMoment() async throws {
        // Given
        let sut = SessionStore(directory: try temporary.make("expire"))
        let old = try SessionName("old/one")
        let held = try SessionName("held")
        let recent = try SessionName("recent")
        
        try await sut.write(Self.record(turns: 1, usedAt: "2026-11-01T09:00:00Z"), for: old)
        try await sut.write(Self.record(turns: 1, usedAt: "2026-11-01T09:00:00Z"), for: held)
        try await sut.write(Self.record(turns: 1, usedAt: "2026-11-20T09:00:00Z"), for: recent)
        try await sut.acquire(held, as: .invoke(runID: nil))
        
        // When
        let expired = await sut.expire(before: try #require(ISO8601.parse("2026-11-15T00:00:00Z")))
        
        // Then
        #expect(expired == [old])
        #expect(await sut.all().map(\.name) == [held, recent])
        
        await sut.release(held)
    }
    
    @Test("a record that names no compact mode is of a session with the automatic one")
    func recordWithoutCompactModeIsAutomatic() throws {
        // Given
        let written = """
        {"provider":"claude","handle":{"session_id":"S-1","turn_index":1},"permission":null,"created_at":"2026-11-20T09:00:00Z",
         "used_at":"2026-11-20T09:00:00Z","turns":1,"compact":"auto","compactions":0,
         "needs_session_start":false,"needs_context_start":false}
        """
        
        // When
        let sut = try JSONDecoder().decode(SessionRecord.self, from: Data(written.utf8))
        
        // Then
        #expect(sut.compactMode == .automatic)
        #expect(sut.summary == nil)
    }
    
    @Test(
        "a record that does not say whether its conversation has turns has them unless a summary waits",
        arguments: [("null", true), (#""the summary""#, false)]
    )
    func recordWithoutTurnsSaysSoByItsSummary(summary: String, expected: Bool) throws {
        // Given
        let written = """
        {"provider":"codex","handle":{},"permission":null,"created_at":"2026-11-20T09:00:00Z",
         "used_at":"2026-11-20T09:00:00Z","turns":1,"compact":"auto","compactions":1,
         "needs_session_start":false,"needs_context_start":true,"summary":\(summary)}
        """
        
        // When
        let sut = try JSONDecoder().decode(SessionRecord.self, from: Data(written.utf8))
        
        // Then
        #expect(sut.hasTurns == expected)
    }
    
    @Test("a record writes the permission it was made without as null, and reads it back as none")
    func permissionLeftOutIsWrittenAsNull() async throws {
        // Given
        let directory = try temporary.make("null-permission")
        let sut = SessionStore(directory: directory)
        let name = try SessionName("kept")
        let record = Self.record(turns: 1, permission: nil)
        
        // When
        try await sut.write(record, for: name)
        
        // Then
        let written = try JSONDecoder().decode(
            [String: JSONValue].self,
            from: Data(contentsOf: directory.appendingPathComponent("kept.json"))
        )
        
        #expect(written["permission"] == .null)
        #expect(written["effort"] == nil)
        #expect(try await sut.record(name) == record)
        #expect(try await sut.entry(name).json()["permission"] == .null)
        #expect(try await sut.entry(name).json()["effort"] == nil)
    }
    
    @Test("a record keeps its effort when set, and shows it on the entry")
    func effortIsKeptAndShown() async throws {
        // Given
        let directory = try temporary.make("effort")
        let sut = SessionStore(directory: directory)
        let name = try SessionName("kept")
        let record = SessionRecord(
            provider: "claude",
            handle: ["session_id": "S-1", "turn_index": 1],
            model: "claude:haiku",
            effort: "high",
            permission: "read",
            createdAt: "2026-11-22T09:00:00Z",
            usedAt: "2026-11-22T09:05:00Z",
            turns: 1,
            compact: .automatic,
            compactMode: .automatic
        )
        
        // When
        try await sut.write(record, for: name)
        
        // Then
        #expect(try await sut.record(name) == record)
        #expect(try await sut.entry(name).json()["effort"] == "high")
    }
    
    @Test("a record that does not hold a permission does not read, and says so where it is shown")
    func recordWithoutAPermissionDoesNotRead() async throws {
        // Given
        let sut = SessionStore(directory: try temporary.make("no-permission"))
        let name = try SessionName("kept")
        
        try temporary.write(Self.unpermitted, to: "no-permission/kept.json")
        
        // When
        let refusal = await #expect(throws: SessionStoreError.self) { try await sut.entry(name) }
        
        // Then
        #expect(refusal?.message.contains("permission") == true, "\(refusal?.message ?? "")")
        #expect(await sut.all().isEmpty)
    }
    
    // MARK: - Public
    // MARK: - Private
    /// A session held to reading, its record without the key `permission`.
    private static let unpermitted = """
        {"provider":"claude","handle":{"session_id":"S-1","turn_index":1},"allowed":["files.read"],
         "permission_mode":"safe","created_at":"2026-11-20T09:00:00Z","used_at":"2026-11-20T09:00:00Z","turns":1,
         "compact":"auto","compactions":0,"needs_session_start":false,"needs_context_start":false}
        """
    
    private static func record(
        turns: Int,
        usedAt: String = "2026-11-22T09:05:00Z",
        permission: String? = "read"
    ) -> SessionRecord {
        SessionRecord(
            provider: "claude",
            handle: ["session_id": "S-1", "turn_index": .int(turns)],
            model: "claude:haiku",
            permission: permission,
            createdAt: "2026-11-22T09:00:00Z",
            usedAt: usedAt,
            turns: turns,
            compact: .automatic,
            compactMode: .automatic
        )
    }
}
