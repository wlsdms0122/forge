//
//  SessionJournalTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/31/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("SessionJournal Tests")
struct SessionJournalTests {
    // MARK: - Property
    private let temporary = TemporaryDirectory("sessionjournal")
    
    // MARK: - Initializer
    // MARK: - Test
    @Test("journal file is created with owner-only 0600 permissions and supports max-length names")
    func journalHasOwnerOnlyPermissionsAndMaxLengthNames() throws {
        // Given
        let directory = try temporary.make("perms")
        let sut = SessionJournal(sessionsDirectory: directory)
        let longComponent = String(repeating: "a", count: SessionName.maximumComponentLength)
        let name = try SessionName("team/\(longComponent)")
        
        // When
        try sut.append(.turnStart(prompt: "hello", attachments: []), for: name)
        
        // Then
        let file = sut.file(of: name)
        let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
        let mode = (attributes[.posixPermissions] as? NSNumber)?.intValue
        
        #expect(mode == 0o600)
        #expect(sut.read(name) == [.turnStart(prompt: "hello", attachments: [])])
    }
    
    @Test("ignores a crash-truncated half line and separates the next append cleanly")
    func ignoresTruncatedHalfLineAndRecoversNextAppend() throws {
        // Given
        let directory = try temporary.make("crash")
        let sut = SessionJournal(sessionsDirectory: directory)
        let name = try SessionName("kept")
        
        try sut.append(.turnStart(prompt: "first", attachments: []), for: name)
        
        let file = sut.file(of: name)
        let handle = try FileHandle(forWritingTo: file)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data("{\"kind\":\"tool_start\",\"id\":\"c1".utf8))
        try handle.close()
        
        // When
        try sut.append(.turnStart(prompt: "second", attachments: []), for: name)
        
        // Then
        #expect(sut.read(name) == [
            .turnStart(prompt: "first", attachments: []),
            .turnStart(prompt: "second", attachments: [])
        ])
    }
    
    @Test("caps huge tool output and trims older entries while preserving leading summary")
    func capsToolOutputAndTrimsFileKeepingSummary() throws {
        // Given
        let directory = try temporary.make("trim")
        let sut = SessionJournal(sessionsDirectory: directory, maximumBytes: 600)
        let name = try SessionName("kept")
        let hugeOutput = String(repeating: "z", count: 5_000)
        let cappedEvent = SessionJournal.entry(
            for: .toolEnded(ToolUse(id: "c1", name: "Bash", input: .null), ToolOutcome(output: hugeOutput))
        )
        
        // When
        try sut.replace(for: name, withSummary: "anchor summary")
        
        for index in 1...10 {
            try sut.append(.turnStart(prompt: "prompt \(index) " + String(repeating: "a", count: 40), attachments: []), for: name)
            try sut.append(.turnEnd(text: "reply \(index) " + String(repeating: "b", count: 40)), for: name)
        }
        
        // Then
        if case let .toolEnd(_, _, _, output) = cappedEvent {
            #expect(output.hasSuffix(" [truncated]"))
            #expect(output.count < hugeOutput.count)
        } else {
            Issue.record("expected toolEnd entry")
        }
        
        let entries = sut.read(name)
        let attributes = try FileManager.default.attributesOfItem(atPath: sut.file(of: name).path)
        let size = (attributes[.size] as? NSNumber)?.intValue ?? 0
        let mode = (attributes[.posixPermissions] as? NSNumber)?.intValue
        
        #expect(entries.first == .summary("anchor summary"))
        #expect(entries.last == .turnEnd(text: "reply 10 " + String(repeating: "b", count: 40)))
        #expect(entries.count < 21)
        #expect(size <= 600)
        #expect(mode == 0o600)
    }
    
    @Test("trim shrinks the file to three quarters of maximumBytes so subsequent appends have headroom")
    func trimShrinksToThreeQuartersForHeadroom() throws {
        // Given
        let directory = try temporary.make("headroom")
        let sut = SessionJournal(sessionsDirectory: directory, maximumBytes: 800)
        let name = try SessionName("kept")
        let url = sut.file(of: name)
        
        // When
        var trimmedSize: Int?
        
        for index in 1...20 {
            let before = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.intValue ?? 0
            try sut.append(.turnEnd(text: "entry-\(index)-" + String(repeating: "a", count: 60)), for: name)
            let after = (try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.intValue ?? 0
            
            if after < before {
                trimmedSize = after
                break
            }
        }
        
        // Then
        let size = try #require(trimmedSize)
        
        #expect(size <= 600)
    }
    
    @Test("render stops at the first non-fitting entry from the tail instead of skipping over it")
    func renderBreaksAtFirstOverflowingTailEntry() throws {
        // Given
        let entries: [SessionJournalEntry] = [
            .turnStart(prompt: "oldest-short", attachments: []),
            .turnStart(prompt: "middle-" + String(repeating: "m", count: 120), attachments: []),
            .turnEnd(text: "newest-short")
        ]
        
        // When
        let rendered = try #require(SessionJournal.render(entries, maximumCharacters: 80))
        
        // Then
        #expect(rendered.contains("[earlier entries omitted: 2]"))
        #expect(rendered.contains("newest-short"))
        #expect(!rendered.contains("oldest-short"))
        #expect(!rendered.contains("middle-"))
    }
    
    @Test("records attachment path and kind without binary bytes and renders unended tools")
    func recordsAttachmentsAndRendersUnendedTools() throws {
        // Given
        let directory = try temporary.make("attach")
        let sut = SessionJournal(sessionsDirectory: directory)
        let name = try SessionName("kept")
        
        // When
        try sut.append(
            .turnStart(
                prompt: "describe image",
                attachments: [.init(path: "shot.png", kind: "image/png")]
            ),
            for: name
        )
        try sut.append(.toolStart(id: "c1", name: "Bash", command: "git status", input: nil, subagent: false), for: name)
        try sut.append(.turnFailed(error: "rate limit"), for: name)
        
        // Then
        let rendered = try #require(SessionJournal.render(sut.read(name)))
        
        #expect(rendered.contains("shot.png (image/png)"))
        #expect(rendered.contains("command=git status"))
        #expect(rendered.contains("[unended: outcome unknown]"))
        #expect(rendered.contains("[turn_failed]\nrate limit"))
    }
    
    @Test("session delete and expiry remove the journal and empty directories without listing journals")
    func deleteAndExpiryRemoveJournal() async throws {
        // Given
        let directory = try temporary.make("cleanup")
        let store = SessionStore(directory: directory)
        let deleted = try SessionName("team/one")
        let expired = try SessionName("team/two")
        let record = SessionRecord(
            provider: "claude",
            handle: ["id": "1"],
            model: "claude:haiku",
            permission: "read",
            createdAt: "2026-11-01T09:00:00Z",
            usedAt: "2026-11-01T09:00:00Z",
            turns: 1,
            compact: .automatic,
            compactMode: .automatic
        )
        
        try await store.write(record, for: deleted)
        try await store.write(record, for: expired)
        await store.appendJournal(.turnStart(prompt: "a", attachments: []), for: deleted)
        await store.appendJournal(.turnStart(prompt: "b", attachments: []), for: expired)
        
        // Journals are never listed as sessions.
        #expect(await store.all().map(\.name) == [deleted, expired])
        
        // When
        try await store.delete(deleted)
        let expiredNames = await store.expire(before: try #require(ISO8601.parse("2026-11-15T00:00:00Z")))
        
        // Then
        let journal = SessionJournal(sessionsDirectory: directory)
        
        #expect(expiredNames == [expired])
        #expect(!FileManager.default.fileExists(atPath: journal.file(of: deleted).path))
        #expect(!FileManager.default.fileExists(atPath: journal.file(of: expired).path))
        #expect(!FileManager.default.fileExists(atPath: journal.root.path))
    }
    
    @Test("sequential invokes append to the same journal while skipping context_start turns")
    func sequentialInvokesAppendAndSkipContextStart() async throws {
        // Given
        let directory = try temporary.make("sequential")
        let store = SessionStore(directory: directory)
        let backend = TranscriptBackend()
        let sut = AgentService(backend: backend, sessions: store)
        let name = try SessionName("kept")
        let settings = AgentSessionSettings(session: .named(name))
        let lifecycle = AgentSessionLifecycle(onContextStart: {
            _ = try await sut.send(prompt: "boot-only")
        })
        
        // When
        _ = try await sut.withSession(settings, lifecycle: lifecycle) {
            .string(try await sut.send(prompt: "first"))
        }
        _ = try await sut.withSession(settings, lifecycle: lifecycle) {
            .string(try await sut.send(prompt: "second"))
        }
        
        // Then
        let entries = await store.readJournal(name)
        let prompts = entries.compactMap { entry -> String? in
            guard case let .turnStart(prompt, _) = entry else { return nil }
            
            return prompt
        }
        
        #expect(prompts == ["first", "second"])
    }
    
    @Test("priority trimming shrinks tool outputs and inputs before dropping prompts, added context, or replies")
    func priorityTrimmingPreservesPromptsAddedContextAndRepliesOverToolNoise() throws {
        // Given
        let directory = try temporary.make("priority-trim")
        let sut = SessionJournal(sessionsDirectory: directory, maximumBytes: 1_100)
        let name = try SessionName("kept")
        let bigToolOutput = String(repeating: "x", count: 600)
        let bigToolInput = String(repeating: "y", count: 600)
        
        // When
        try sut.append(.turnStart(prompt: "important-prompt-keep", attachments: []), for: name)
        try sut.append(.toolStart(id: "c1", name: "Bash", command: "ls", input: bigToolInput, subagent: false), for: name)
        try sut.append(.toolEnd(id: "c1", name: "Bash", status: "succeeded", output: bigToolOutput), for: name)
        try sut.append(.contextAdded(id: "c1", name: "Bash", text: "important-letter-keep"), for: name)
        try sut.append(.turnEnd(text: "important-reply-keep"), for: name)
        
        // Then
        let entries = sut.read(name)
        let rendered = try #require(SessionJournal.render(entries, maximumCharacters: 500))
        
        #expect(rendered.contains("important-prompt-keep"))
        #expect(rendered.contains("important-letter-keep"))
        #expect(rendered.contains("important-reply-keep"))
        #expect(!rendered.contains(bigToolOutput))
        #expect(!rendered.contains(bigToolInput))
    }
    
    // MARK: - Public
    // MARK: - Private
}
