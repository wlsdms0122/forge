//
//  AgentServiceCompactionTests.swift
//  ForgeTests
//
//  Created by JSilver on 11/22/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("AgentService Compaction Tests")
struct AgentServiceCompactionTests {
    // MARK: - Property
    private let temporary = TemporaryDirectory("liveagent-compaction")
    
    // MARK: - Initializer
    // MARK: - Lifecycle
    // MARK: - Test
    @Test("a kept session past the context limit is compacted as the next invoke takes it up")
    func sessionPastTheLimitIsCompactedAsTheNextInvokeTakesItUp() async throws {
        // Given
        let directory = try temporary.make("limit")
        let backend = TranscriptBackend()
        let sut = Self.agent(backend, directory, contextLimit: 2500)
        let name = try SessionName("kept")
        
        _ = try await sut.withSession(AgentSessionSettings(session: .named(name))) {
            _ = try await sut.send(prompt: "one")
            _ = try await sut.send(prompt: "two")
            
            return .string(try await sut.send(prompt: "three"))
        }
        
        // When
        let reply = try await sut.withSession(AgentSessionSettings(session: .named(name))) {
            _ = try await sut.send(prompt: "four")
            
            return .string(try await sut.send(prompt: "five"))
        }
        
        // Then
        let record = try #require(try await SessionStore(directory: directory).record(name))
        
        #expect(reply == .string("…,four,five"))
        #expect(backend.compactions.elements.count == 1)
        #expect(record.compactions == 1)
        #expect(record.turns == 5)
    }
    
    @Test("the turns of one invoke are not compacted apart, however large they grow")
    func turnsOfOneInvokeAreNotCompactedApart() async throws {
        // Given
        let directory = try temporary.make("body")
        let backend = TranscriptBackend()
        let sut = Self.agent(backend, directory, contextLimit: 500)
        let name = try SessionName("kept")
        
        // When
        let reply = try await sut.withSession(AgentSessionSettings(session: .named(name))) {
            _ = try await sut.send(prompt: "one")
            _ = try await sut.send(prompt: "two")
            
            return .string(try await sut.send(prompt: "three"))
        }
        
        // Then
        #expect(reply == .string("one,two,three"))
        #expect(backend.compactions.elements.isEmpty)
    }
    
    @Test("a session made with a size of its own is compacted past that one")
    func sessionWithItsOwnLimitIsCompactedPastIt() async throws {
        // Given
        let directory = try temporary.make("own")
        let backend = TranscriptBackend()
        let sut = Self.agent(backend, directory)
        let name = try SessionName("kept")
        
        _ = try await sut.withSession(AgentSessionSettings(session: .named(name), compact: .limit(500))) {
            .string(try await sut.send(prompt: "one"))
        }
        
        // When
        let reply = try await sut.withSession(AgentSessionSettings(session: .named(name))) {
            .string(try await sut.send(prompt: "two"))
        }
        
        // Then
        #expect(reply == .string("…,two"))
        #expect(backend.compactions.elements.count == 1)
    }
    
    @Test("a session whose cache has expired is compacted past the cold floor")
    func coldSessionPastTheFloorIsCompacted() async throws {
        // Given
        let directory = try temporary.make("cold")
        let backend = TranscriptBackend()
        let sut = Self.agent(backend, directory, coldCompactFloor: 500)
        let settings = AgentSessionSettings(session: .named(try SessionName("kept")))
        
        _ = try await sut.withSession(settings) { .string(try await sut.send(prompt: "one")) }
        try await Self.age(try SessionName("kept"), in: directory, by: 2 * 3600)
        
        // When
        let reply = try await sut.withSession(settings) { .string(try await sut.send(prompt: "two")) }
        
        // Then
        #expect(reply == .string("…,two"))
        #expect(backend.compactions.elements.count == 1)
    }
    
    @Test("a session is left whole, however large or cold, where no size is set")
    func sessionWithNoSizeSetIsNotCompacted() async throws {
        // Given
        let directory = try temporary.make("unset")
        let backend = TranscriptBackend(tokensPerPrompt: 1_000_000)
        let sut = Self.agent(backend, directory)
        let settings = AgentSessionSettings(session: .named(try SessionName("kept")))
        
        _ = try await sut.withSession(settings) { .string(try await sut.send(prompt: "one")) }
        try await Self.age(try SessionName("kept"), in: directory, by: 2 * 3600)
        
        // When
        let reply = try await sut.withSession(settings) { .string(try await sut.send(prompt: "two")) }
        
        // Then
        #expect(reply == .string("one,two"))
        #expect(backend.compactions.elements.isEmpty)
    }
    
    @Test("a session whose cache still stands is not compacted under the limit")
    func warmSessionUnderTheLimitIsNotCompacted() async throws {
        // Given
        let directory = try temporary.make("warm")
        let backend = TranscriptBackend()
        let sut = Self.agent(backend, directory, coldCompactFloor: 500)
        let settings = AgentSessionSettings(session: .named(try SessionName("kept")))
        
        _ = try await sut.withSession(settings) { .string(try await sut.send(prompt: "one")) }
        try await Self.age(try SessionName("kept"), in: directory, by: 600)
        
        // When
        let reply = try await sut.withSession(settings) { .string(try await sut.send(prompt: "two")) }
        
        // Then
        #expect(reply == .string("one,two"))
        #expect(backend.compactions.elements.isEmpty)
    }
    
    @Test("a backend without a cache has no cold session")
    func backendWithoutACacheHasNoColdSession() async throws {
        // Given
        let directory = try temporary.make("cacheless")
        let backend = TranscriptBackend(cacheLifetime: nil)
        let sut = Self.agent(backend, directory, coldCompactFloor: 500)
        let settings = AgentSessionSettings(session: .named(try SessionName("kept")))
        
        _ = try await sut.withSession(settings) { .string(try await sut.send(prompt: "one")) }
        try await Self.age(try SessionName("kept"), in: directory, by: 2 * 3600)
        
        // When
        _ = try await sut.withSession(settings) { .string(try await sut.send(prompt: "two")) }
        
        // Then
        #expect(backend.compactions.elements.isEmpty)
    }
    
    @Test("omitting compact preserves compact none while explicitly writing automatic compacts the session")
    func sessionMadeWithCompactOffIsNeverCompacted() async throws {
        // Given
        let directory = try temporary.make("off")
        let backend = TranscriptBackend()
        let sut = Self.agent(backend, directory, contextLimit: 500)
        let name = try SessionName("kept")
        
        _ = try await sut.withSession(AgentSessionSettings(session: .named(name), compact: CompactionPolicy.none)) {
            .string(try await sut.send(prompt: "one"))
        }
        
        // When
        let stayed = try await sut.withSession(AgentSessionSettings(session: .named(name))) {
            .string(try await sut.send(prompt: "two"))
        }
        let reconciled = try await sut.withSession(AgentSessionSettings(session: .named(name), compact: .automatic)) {
            .string(try await sut.send(prompt: "three"))
        }
        
        // Then
        #expect(stayed == .string("one,two"))
        #expect(reconciled == .string("…,three"))
        #expect(backend.compactions.elements.count == 1)
    }
    
    @Test("a session without a name is never compacted by the daemon")
    func unnamedSessionIsNotCompacted() async throws {
        // Given
        let backend = TranscriptBackend()
        let sut = Self.agent(backend, try temporary.make("unnamed"), contextLimit: 500)
        
        // When
        let reply = try await sut.withSession(AgentSessionSettings()) {
            _ = try await sut.send(prompt: "one")
            
            return .string(try await sut.send(prompt: "two"))
        }
        
        // Then
        #expect(reply == .string("one,two"))
        #expect(backend.compactions.elements.isEmpty)
    }
    
    @Test("a kept session whose conversation is gone when it is compacted renews from its journal")
    func compactionThatFindsTheConversationGoneRenewsTheSession() async throws {
        // Given
        let directory = try temporary.make("lost")
        let backend = TranscriptBackend()
        let sut = Self.agent(backend, directory, contextLimit: 500)
        let name = try SessionName("kept")
        let settings = AgentSessionSettings(session: .named(name))
        
        _ = try await sut.withSession(settings) { .string(try await sut.send(prompt: "one")) }
        backend.forgetAll()
        
        // When
        let reply = try await sut.withSession(settings) { .string(try await sut.send(prompt: "two")) }
        
        // Then
        let record = try #require(try await SessionStore(directory: directory).record(name))
        
        guard case let .string(text) = reply else {
            Issue.record("expected string reply")
            return
        }
        
        #expect(text.contains("<summary>"))
        #expect(text.hasSuffix("\n\ntwo"))
        #expect(record.turns == 2)
        #expect(record.compactions == 0)
    }
    
    @Test("a compaction that leaves the conversation as it was fails the turn")
    func compactionThatCutNothingFailsTheTurn() async throws {
        // Given
        let directory = try temporary.make("uncut")
        let backend = TranscriptBackend(compacts: false)
        let sut = Self.agent(backend, directory, contextLimit: 500)
        let name = try SessionName("kept")
        
        _ = try await sut.withSession(AgentSessionSettings(session: .named(name))) {
            .string(try await sut.send(prompt: "one"))
        }
        
        // When / Then
        await #expect(throws: BackendProtocolViolation.self) {
            _ = try await sut.withSession(AgentSessionSettings(session: .named(name))) {
                .string(try await sut.send(prompt: "two"))
            }
        }
        
        let record = try #require(try await SessionStore(directory: directory).record(name))
        
        #expect(record.compactions == 0)
        #expect(record.turns == 1)
    }
    
    @Test("a turn that compacts the conversation is recorded as a compaction")
    func turnThatCompactsIsRecordedAsACompaction() async throws {
        // Given
        let directory = try temporary.make("during")
        let backend = TranscriptBackend(overflowingPrompt: "two")
        let sut = Self.agent(backend, directory)
        let name = try SessionName("kept")
        
        // When
        _ = try await sut.withSession(AgentSessionSettings(session: .named(name))) {
            _ = try await sut.send(prompt: "one")
            
            return .string(try await sut.send(prompt: "two"))
        }
        
        // Then
        let record = try #require(try await SessionStore(directory: directory).record(name))
        
        #expect(backend.compactions.elements.isEmpty)
        #expect(record.compactions == 1)
        #expect(record.turns == 2)
    }
    
    @Test("a compact step compacts a session made with compact none")
    func compactStepCompactsASessionMadeWithCompactOff() async throws {
        // Given
        let directory = try temporary.make("asked")
        let backend = TranscriptBackend()
        let sut = Self.agent(backend, directory)
        let name = try SessionName("kept")
        
        // When
        let reply = try await sut.withSession(AgentSessionSettings(session: .named(name), compact: CompactionPolicy.none)) {
            _ = try await sut.send(prompt: "one")
            
            let isCompacted = try await sut.compact()
            
            return .array([.bool(isCompacted), .string(try await sut.send(prompt: "two"))])
        }
        
        // Then
        let record = try #require(try await SessionStore(directory: directory).record(name))
        
        #expect(reply == .array([.bool(true), .string("…,two")]))
        #expect(record.compactions == 1)
        #expect(record.turns == 2)
    }
    
    @Test("an agent step's turn and a compact step's compaction run on the node of the step that called each")
    func turnAndCompactionRunOnTheNodeOfTheirStep() async throws {
        // Given
        let directory = try temporary.make("noded")
        let backend = TranscriptBackend()
        let sut = Self.agent(backend, directory)
        let name = try SessionName("noded")
        let called = OrderedCollector<String?>()
        
        // When
        _ = try await sut.withSession(AgentSessionSettings(session: .named(name), compact: CompactionPolicy.none)) {
            _ = try await LogContext.childNode {
                called.append(LogContext.nodeID)
                
                return try await sut.send(prompt: "one")
            }
            
            return .bool(try await LogContext.childNode {
                called.append(LogContext.nodeID)
                
                return try await sut.compact()
            })
        }
        
        // Then
        #expect(called.elements.count == 2)
        #expect(backend.nodes.elements == called.elements)
    }
    
    @Test("a compact step before the session's first turn compacts nothing")
    func compactStepBeforeTheFirstTurnCompactsNothing() async throws {
        // Given
        let backend = TranscriptBackend()
        let sut = Self.agent(backend, try temporary.make("untouched"))
        
        // When
        let reply = try await sut.withSession(AgentSessionSettings()) { .bool(try await sut.compact()) }
        
        // Then
        #expect(reply == .bool(false))
        #expect(backend.compactions.elements.isEmpty)
    }
    
    @Test("a compact step outside a session is refused")
    func compactStepOutsideASessionIsRefused() async throws {
        // Given
        let sut = Self.agent(TranscriptBackend(), try temporary.make("outside"))
        
        // When / Then
        await #expect(throws: AgentSessionMissing.self) { _ = try await sut.compact() }
    }
    
    @Test("a compact step that finds a kept session's conversation gone renews from journal, or returns false when journal is empty")
    func compactStepThatFindsTheConversationGoneStartsANewOne() async throws {
        // Given
        let directory = try temporary.make("asked-lost")
        let backend = TranscriptBackend()
        let store = SessionStore(directory: directory)
        let sut = AgentService(
            backend: backend,
            sessions: store,
            compaction: CompactionSettings(summary: Self.summaryCompaction)
        )
        let name = try SessionName("kept")
        let settings = AgentSessionSettings(session: .named(name))
        
        _ = try await sut.withSession(settings) { .string(try await sut.send(prompt: "one")) }
        backend.forgetAll()
        
        // When (journal present)
        let renewed = try await sut.withSession(settings) {
            let isCompacted = try await sut.compact()
            
            return .array([.bool(isCompacted), .string(try await sut.send(prompt: "two"))])
        }
        
        // When (empty journal)
        await store.deleteJournal(name)
        backend.forgetAll()
        let empty = try await sut.withSession(settings) {
            let isCompacted = try await sut.compact()
            
            return .array([.bool(isCompacted), .string(try await sut.send(prompt: "three"))])
        }
        
        // Then
        if case let .array(items) = renewed, items.count == 2, case let .string(text) = items[1] {
            #expect(items[0] == .bool(true))
            #expect(text.contains("<summary>"))
            #expect(text.hasSuffix("\n\ntwo"))
        } else {
            Issue.record("expected array result")
        }
        #expect(empty == .array([.bool(false), .string("three")]))
    }
    
    @Test("a session made with compact mode builtin is compacted by Forge, whatever its backend has")
    func builtinModeSummarizesOnACompactingBackend() async throws {
        // Given
        let directory = try temporary.make("builtin")
        let backend = TranscriptBackend()
        let sut = Self.agent(backend, directory)
        let name = try SessionName("kept")
        
        // When
        let reply = try await sut.withSession(AgentSessionSettings(session: .named(name), compactMode: .builtin)) {
            _ = try await sut.send(prompt: "one")
            
            let isCompacted = try await sut.compact()
            
            return .array([.bool(isCompacted), .string(try await sut.send(prompt: "two"))])
        }
        
        // Then
        let record = try #require(try await SessionStore(directory: directory).record(name))
        let invocations = backend.invocations.elements
        let conversations = invocations.map { invocation in (invocation.session as? TranscriptBackend.Session)?.id }
        
        #expect(
            reply == .array([.bool(true), .string(Self.summaryCompaction.opening("two", after: "one,summarize"))])
        )
        #expect(backend.compactions.elements.isEmpty)
        #expect(invocations.map(\.isSummaryRequest) == [false, true, false])
        #expect(conversations[0] == conversations[1])
        #expect(conversations[1] != conversations[2])
        #expect(record.compactions == 1)
        #expect(record.turns == 2)
        #expect(record.summary == nil)
    }
    
    @Test("a session whose backend has no compaction of its own is compacted by Forge")
    func automaticModeSummarizesOnAPlainBackend() async throws {
        // Given
        let directory = try temporary.make("plain")
        let sut = Self.agent(PlainTranscriptBackend(), directory, contextLimit: 2500)
        let name = try SessionName("kept")
        
        _ = try await sut.withSession(AgentSessionSettings(session: .named(name))) {
            _ = try await sut.send(prompt: "one")
            _ = try await sut.send(prompt: "two")
            
            return .string(try await sut.send(prompt: "three"))
        }
        
        // When
        let reply = try await sut.withSession(AgentSessionSettings(session: .named(name))) {
            .string(try await sut.send(prompt: "four"))
        }
        
        // Then
        let record = try #require(try await SessionStore(directory: directory).record(name))
        
        #expect(reply == .string(Self.summaryCompaction.opening("four", after: "one,two,three,summarize")))
        #expect(record.compactions == 1)
    }
    
    @Test("compact mode provider is refused on a backend with no compaction of its own")
    func providerModeNeedsACompactingBackend() async throws {
        // Given
        let sut = Self.agent(PlainTranscriptBackend(), try temporary.make("refused"))
        
        // When / Then
        await #expect(throws: AgentValidationError.self) {
            _ = try await sut.withSession(AgentSessionSettings(compactMode: .provider)) { .null }
        }
    }
    
    @Test("a summary no turn has opened with waits in the record for the next invoke's first turn")
    func summaryWaitsForTheNextInvoke() async throws {
        // Given
        let directory = try temporary.make("waits")
        let sut = Self.agent(TranscriptBackend(), directory)
        let name = try SessionName("kept")
        
        let compacted = try await sut.withSession(AgentSessionSettings(session: .named(name), compactMode: .builtin)) {
            _ = try await sut.send(prompt: "one")
            
            // The second finds a conversation no turn has gone into.
            return .array([.bool(try await sut.compact()), .bool(try await sut.compact())])
        }
        let waiting = try #require(try await SessionStore(directory: directory).record(name))
        
        // When
        let reply = try await sut.withSession(AgentSessionSettings(session: .named(name))) {
            .string(try await sut.send(prompt: "two"))
        }
        
        // Then
        let record = try #require(try await SessionStore(directory: directory).record(name))
        
        #expect(compacted == .array([.bool(true), .bool(false)]))
        #expect(waiting.summary == "one,summarize")
        #expect(reply == .string(Self.summaryCompaction.opening("two", after: "one,summarize")))
        #expect(record.summary == nil)
        #expect(record.compactions == 1)
    }
    
    @Test("a summary whose first turn failed opens another conversation with the next invoke's first turn")
    func summaryWhoseTurnFailedOpensAnotherConversation() async throws {
        // Given
        let backend = TranscriptBackend(
            failingPrompt: Self.summaryCompaction.opening("two", after: "one,summarize")
        )
        let sut = Self.agent(backend, try temporary.make("summary-turn-failed"))
        let settings = AgentSessionSettings(session: .named(try SessionName("kept")), compactMode: .builtin)
        
        _ = try await sut.withSession(settings) {
            _ = try await sut.send(prompt: "one")
            
            return .bool(try await sut.compact())
        }
        
        await #expect(throws: BackendNonzeroExit.self) {
            _ = try await sut.withSession(settings) { .string(try await sut.send(prompt: "two")) }
        }
        
        // When
        let reply = try await sut.withSession(settings) { .string(try await sut.send(prompt: "three")) }
        
        // Then
        #expect(reply == .string(Self.summaryCompaction.opening("three", after: "one,summarize")))
    }
    
    // MARK: - Public
    // MARK: - Private
    private static let summaryCompaction = SummaryCompaction(request: "summarize")
    
    private static func agent(
        _ backend: any Backend,
        _ directory: URL,
        contextLimit: Int? = nil,
        coldCompactFloor: Int? = nil
    ) -> AgentService {
        AgentService(
            backend: backend,
            sessions: SessionStore(directory: directory),
            compaction: CompactionSettings(
                contextLimit: contextLimit,
                coldCompactFloor: coldCompactFloor,
                summary: summaryCompaction
            )
        )
    }
    
    /// Moves the session's last use back, as time passing between two invokes does.
    private static func age(_ name: SessionName, in directory: URL, by seconds: TimeInterval) async throws {
        let store = SessionStore(directory: directory)
        var record = try #require(try await store.record(name))
        
        record.usedAt = ISO8601.string(Date().addingTimeInterval(-seconds))
        
        try await store.write(record, for: name)
    }
}
