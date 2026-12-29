//
//  SessionHoldMethodTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/9/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("SessionHoldMethod Tests")
struct SessionHoldMethodTests {
    private struct StreamSink: EventSink {
        // MARK: - Property
        let continuation: AsyncStream<JSONValue>.Continuation
        
        // MARK: - Initializer
        // MARK: - Public
        func emit(_ frame: JSONValue) async {
            continuation.yield(frame)
        }
        
        // MARK: - Private
    }
    
    // MARK: - Property
    private let temporary = TemporaryDirectory("sessionhold")
    
    // MARK: - Initializer
    // MARK: - Test
    @Test("a hold of a name with no record is refused, and nothing is held")
    func holdOfUnknownNameIsRefused() async throws {
        // Given
        let store = SessionStore(directory: try temporary.make("unknown"))
        let sut = SessionHoldMethod(store: store)
        let (_, continuation) = AsyncStream.makeStream(of: JSONValue.self)
        
        // When / Then
        await #expect(throws: SessionStoreError.self) {
            try await sut.handle(Self.request(name: "absent"), sink: StreamSink(continuation: continuation))
        }
        #expect(await store.all().isEmpty)
    }
    
    @Test("a hold waits behind the invoke that holds the name, and answers once it holds it")
    func holdWaitsBehindInvoke() async throws {
        // Given
        let store = SessionStore(directory: try temporary.make("behind"))
        let sut = SessionHoldMethod(store: store)
        let name = try SessionName("kept")
        let (frames, continuation) = AsyncStream.makeStream(of: JSONValue.self)
        
        try await store.write(Self.record(), for: name)
        try await store.acquire(name, as: .invoke(runID: "wf-1"))
        
        let hold = Task { try await sut.handle(Self.request(name: "kept"), sink: StreamSink(continuation: continuation)) }
        
        while try await store.entry(name).waiting < 1 { await Task.yield() }
        
        // When
        await store.release(name)
        
        var iterator = frames.makeAsyncIterator()
        let ack = try #require(await iterator.next())
        
        // Then
        #expect(ack["id"]?.stringValue == "r-hold")
        #expect(ack["result"]?["session"]?["holder"]?["kind"]?.stringValue == "hold")
        #expect(try await store.entry(name).holder == .hold(pid: 42, command: "claude --resume S-1"))
        
        hold.cancel()
        _ = try? await hold.value
    }
    
    @Test("cancelling a hold lets the name go to who waits next")
    func cancelledHoldLetsTheNameGo() async throws {
        // Given
        let store = SessionStore(directory: try temporary.make("cancel"))
        let sut = SessionHoldMethod(store: store)
        let name = try SessionName("kept")
        let (frames, continuation) = AsyncStream.makeStream(of: JSONValue.self)
        
        try await store.write(Self.record(), for: name)
        
        let hold = Task { try await sut.handle(Self.request(name: "kept"), sink: StreamSink(continuation: continuation)) }
        
        var iterator = frames.makeAsyncIterator()
        _ = try #require(await iterator.next())
        
        let invoke = Task { try await store.acquire(name, as: .invoke(runID: "wf-2")) }
        
        while try await store.entry(name).waiting < 1 { await Task.yield() }
        
        // When
        hold.cancel()
        
        // Then
        await #expect(throws: CancellationError.self) { try await hold.value }
        try await invoke.value
        #expect(try await store.entry(name).holder == .invoke(runID: "wf-2"))
        
        await store.release(name)
    }
    
    @Test("a hold that ends leaves the session last used now, at the size the daemon last measured")
    func endedHoldMarksTheSessionUsed() async throws {
        // Given
        let store = SessionStore(directory: try temporary.make("used"))
        let sut = SessionHoldMethod(store: store)
        let name = try SessionName("kept")
        let (frames, continuation) = AsyncStream.makeStream(of: JSONValue.self)
        let start = Date()
        
        var record = Self.record()
        record.usedAt = "2000-01-01T00:00:00Z"
        record.contextTokens = 120_000
        try await store.write(record, for: name)
        
        let hold = Task { try await sut.handle(Self.request(name: "kept"), sink: StreamSink(continuation: continuation)) }
        
        var iterator = frames.makeAsyncIterator()
        _ = try #require(await iterator.next())
        
        // When
        hold.cancel()
        _ = try? await hold.value
        
        // Then
        let kept = try #require(try await store.record(name))
        let usedAt = try #require(ISO8601.parse(kept.usedAt))
        
        #expect(usedAt.timeIntervalSince(start) > -1)
        #expect(kept.contextTokens == 120_000)
        #expect(await store.expire(before: start.addingTimeInterval(-60)).isEmpty)
    }
    
    // MARK: - Public
    // MARK: - Private
    private static func request(name: String) -> RPCRequest {
        RPCRequest(
            id: "r-hold",
            method: "session.hold",
            params: ["name": .string(name), "pid": 42, "command": "claude --resume S-1"]
        )
    }
    
    private static func record() -> SessionRecord {
        SessionRecord(
            provider: "claude",
            handle: ["session_id": "S-1", "turn_index": 1],
            model: "claude:haiku",
            permission: nil,
            createdAt: "2026-12-09T09:00:00Z",
            usedAt: "2026-12-09T09:00:00Z",
            turns: 1,
            compact: .automatic,
            compactMode: .automatic
        )
    }
}
