//
//  AgentServiceNamedSessionTests.swift
//  ForgeTests
//
//  Created by JSilver on 11/22/26.
//

@testable import Forge
import Foundation
import Testing
import Warp

@Suite("AgentService named session Tests")
struct AgentServiceNamedSessionTests {
    // MARK: - Property
    private let temporary = TemporaryDirectory("liveagent-session")
    
    // MARK: - Initializer
    // MARK: - Test
    @Test("a later invoke of a name continues the conversation, over a store and an agent of its own")
    func namedSessionContinuesAcrossInvokes() async throws {
        // Given
        let directory = try temporary.make("continue")
        let backend = TranscriptBackend()
        let settings = AgentSessionSettings(session: .named(try SessionName("review/survey")))
        
        let earlier = Self.agent(backend, directory)
        
        _ = try await earlier.withSession(settings) {
            .string(try await earlier.send(prompt: "first"))
        }
        
        // When
        let sut = Self.agent(backend, directory)
        let reply = try await sut.withSession(settings) {
            .string(try await sut.send(prompt: "second"))
        }
        
        // Then
        let record = try #require(try await SessionStore(directory: directory).record(try SessionName("review/survey")))
        
        #expect(reply == .string("first,second"))
        #expect(record.turns == 2)
        #expect(record.contextTokens == 2000)
    }
    
    @Test("omitted settings keep the session's own, explicit same-provider settings reconcile in place, and cwd is each invoke's")
    func sessionSettingsStandOverALaterInvoke() async throws {
        // Given
        let directory = try temporary.make("settings")
        let backend = TranscriptBackend()
        let sut = Self.agent(backend, directory)
        let first = AgentSessionSettings(
            model: "claude:haiku",
            effort: "high",
            permission: "read",
            cwd: "/first",
            session: .named(try SessionName("kept"))
        )
        let omitted = AgentSessionSettings(
            cwd: "/second",
            session: .named(try SessionName("kept"))
        )
        let updated = AgentSessionSettings(
            model: "claude:opus",
            effort: "low",
            permission: "full",
            cwd: "/third",
            session: .named(try SessionName("kept"))
        )
        
        _ = try await sut.withSession(first) { .string(try await sut.send(prompt: "one")) }
        
        // When
        _ = try await sut.withSession(omitted) { .string(try await sut.send(prompt: "two")) }
        let keptAgent = try #require(backend.invocations.elements.last?.agent)
        
        _ = try await sut.withSession(updated) { .string(try await sut.send(prompt: "three")) }
        let updatedAgent = try #require(backend.invocations.elements.last?.agent)
        
        // Then
        let record = try #require(try await SessionStore(directory: directory).record(try SessionName("kept")))
        
        #expect(keptAgent.model?.displayName == "claude:haiku")
        #expect(keptAgent.effort == "high")
        #expect(keptAgent.permission == "read")
        #expect(keptAgent.workingDirectory == "/second")
        #expect(updatedAgent.model?.displayName == "claude:opus")
        #expect(updatedAgent.effort == "low")
        #expect(updatedAgent.permission == "full")
        #expect(updatedAgent.workingDirectory == "/third")
        #expect(record.model == "claude:opus")
        #expect(record.effort == "low")
        #expect(record.permission == "full")
        #expect(record.turns == 3)
    }
    
    @Test("two invokes of one name run one after the other")
    func invokesOfOneNameRunInTurn() async throws {
        // Given
        let directory = try temporary.make("turns")
        let backend = TranscriptBackend()
        let store = SessionStore(directory: directory)
        let sut = AgentService(backend: backend, sessions: store)
        let settings = AgentSessionSettings(session: .named(try SessionName("shared")))
        let (entered, enteredSignal) = AsyncStream<Void>.makeStream()
        let (leave, leaveSignal) = AsyncStream<Void>.makeStream()
        
        let first = Task {
            try await sut.withSession(settings) {
                let text = try await sut.send(prompt: "a1")
                
                enteredSignal.yield()
                for await _ in leave { break }
                
                return .string(text + "|" + (try await sut.send(prompt: "a2")))
            }
        }
        
        for await _ in entered { break }
        
        // When
        let second = Task {
            try await sut.withSession(settings) {
                .string(try await sut.send(prompt: "b1"))
            }
        }
        
        while try await store.entry(try SessionName("shared")).waiting < 1 { await Task.yield() }
        
        leaveSignal.yield()
        
        // Then
        #expect(try await first.value == .string("a1|a1,a2"))
        #expect(try await second.value == .string("a1,a2,b1"))
        #expect(try await store.entry(try SessionName("shared")).holder == nil)
    }
    
    @Test("an invoke inside a session of the same name joins it rather than waiting for itself")
    func reenteringAHeldNameJoins() async throws {
        // Given
        let backend = TranscriptBackend()
        let sut = Self.agent(backend, try temporary.make("join"))
        let outer = AgentSessionSettings(session: .named(try SessionName("outer")))
        let other = AgentSessionSettings(session: .named(try SessionName("other")))
        
        // When
        let reply = try await sut.withSession(outer) {
            _ = try await sut.send(prompt: "o1")
            
            return try await sut.withSession(other) {
                try await sut.withSession(outer) {
                    .string(try await sut.send(prompt: "o2"))
                }
            }
        }
        
        // Then
        #expect(reply == .string("o1,o2"))
    }
    
    @Test("a spelling that differs only in case joins the held session, and is refused in a fan-out piece")
    func caseVariantIsTheHeldName() async throws {
        // Given
        let sut = Self.agent(TranscriptBackend(), try temporary.make("case"))
        let outer = AgentSessionSettings(session: .named(try SessionName("Review/Survey")))
        let inner = AgentSessionSettings(session: .named(try SessionName("review/survey")))
        
        // When
        let reply = try await sut.withSession(outer) {
            _ = try await sut.send(prompt: "o1")
            
            return try await sut.withSession(inner) { .string(try await sut.send(prompt: "o2")) }
        }
        
        // Then
        #expect(reply == .string("o1,o2"))
        await #expect(throws: SessionStoreError.self) {
            _ = try await sut.withSession(outer) {
                try await AgentSession.apart {
                    try await sut.withSession(inner) { .null }
                }
            }
        }
    }
    
    @Test("a name whose conversation the backend lost renews from its journal under the same name")
    func lostConversationStartsOver() async throws {
        // Given
        let directory = try temporary.make("lost")
        let backend = TranscriptBackend()
        let sut = Self.agent(backend, directory)
        let settings = AgentSessionSettings(
            model: "claude:haiku",
            effort: "high",
            session: .named(try SessionName("kept"))
        )
        
        _ = try await sut.withSession(settings) { .string(try await sut.send(prompt: "before")) }
        
        let before = try #require(try await SessionStore(directory: directory).record(try SessionName("kept")))
        
        backend.forgetAll()
        
        // When
        let reply = try await sut.withSession(settings) {
            .string(try await sut.send(prompt: "after"))
        }
        
        // Then
        let after = try #require(try await SessionStore(directory: directory).record(try SessionName("kept")))
        
        guard case let .string(text) = reply else {
            Issue.record("expected string reply")
            return
        }
        
        #expect(text.contains("<summary>"))
        #expect(text.hasSuffix("\n\nafter"))
        #expect(after.turns == 2)
        #expect(after.handle != before.handle)
        #expect(after.model == "claude:haiku")
        #expect(after.effort == "high")
    }
    
    @Test("a conversation lost after a turn of this invoke fails the turn as a nonzero exit")
    func conversationLostMidInvokeFails() async throws {
        // Given
        let directory = try temporary.make("midlost")
        let backend = TranscriptBackend()
        let sut = Self.agent(backend, directory)
        
        // When / Then
        await #expect(throws: BackendNonzeroExit.self) {
            _ = try await sut.withSession(AgentSessionSettings(session: .named(try SessionName("kept")))) {
                _ = try await sut.send(prompt: "one")
                
                backend.forgetAll()
                
                return .string(try await sut.send(prompt: "two"))
            }
        }
        #expect(try await SessionStore(directory: directory).record(try SessionName("kept"))?.turns == 1)
    }
    
    @Test("a piece of a fan-out that names a session held around the fan-out is refused rather than left waiting")
    func fanOutPieceCannotEnterASessionHeldAroundIt() async throws {
        // Given
        let store = SessionStore(directory: try temporary.make("fanout"))
        let sut = AgentService(backend: TranscriptBackend(), sessions: store)
        let settings = AgentSessionSettings(session: .named(try SessionName("outer")))
        // When / Then
        await #expect(throws: SessionStoreError.self) {
            _ = try await sut.withSession(settings) {
                try await AgentSession.apart {
                    try await sut.withSession(settings) { .null }
                }
            }
        }
        
        try await store.acquire(try SessionName("outer"), as: .invoke(runID: nil))
        await store.release(try SessionName("outer"))
    }
    
    @Test("a session made without a model stays on its backend when another is registered later")
    func modelLessSessionStaysOnItsBackend() async throws {
        // Given
        let directory = try temporary.make("pinned")
        let backend = TranscriptBackend()
        let settings = AgentSessionSettings(session: .named(try SessionName("kept")))
        let earlier = Self.agent(backend, directory)
        
        _ = try await earlier.withSession(settings) { .string(try await earlier.send(prompt: "one")) }
        
        // When
        let sut = AgentService(
            backends: BackendRegistry(["claude": backend, "codex": StubBackend()]),
            sessions: SessionStore(directory: directory)
        )
        let reply = try await sut.withSession(settings) { .string(try await sut.send(prompt: "two")) }
        
        // Then
        #expect(reply == .string("one,two"))
    }
    
    @Test("a session without a name leaves no record")
    func unnamedSessionLeavesNoRecord() async throws {
        // Given
        let directory = try temporary.make("unnamed")
        let sut = Self.agent(TranscriptBackend(), directory)
        
        // When
        let reply = try await sut.withSession(AgentSessionSettings()) {
            _ = try await sut.send(prompt: "one")
            
            return .string(try await sut.send(prompt: "two"))
        }
        
        // Then
        #expect(reply == .string("one,two"))
        #expect(await SessionStore(directory: directory).all().isEmpty)
    }
    
    @Test("a named session on a backend that keeps none is refused before a turn, and the name is let go")
    func backendThatKeepsNoSessionRefusesAName() async throws {
        // Given
        let store = SessionStore(directory: try temporary.make("notkept"))
        let recorder = AgentRecorder()
        let sut = AgentService(backend: recorder, sessions: store)
        
        // When
        await #expect(throws: BackendSessionNotKept.self) {
            _ = try await sut.withSession(AgentSessionSettings(session: .named(try SessionName("kept")))) {
                .string(try await sut.send(prompt: "never"))
            }
        }
        
        // Then
        #expect(recorder.invocations.elements.isEmpty)
        
        try await store.acquire(try SessionName("kept"), as: .invoke(runID: nil))
        await store.release(try SessionName("kept"))
    }
    
    @Test("a named session no turn finished in keeps no record")
    func sessionWithoutAFinishedTurnKeepsNoRecord() async throws {
        // Given
        let directory = try temporary.make("failed")
        let sut = Self.agent(TranscriptBackend(), directory)
        
        // When
        await #expect(throws: CancellationError.self) {
            _ = try await sut.withSession(AgentSessionSettings(session: .named(try SessionName("kept")))) {
                throw CancellationError()
            }
        }
        
        // Then
        #expect(await SessionStore(directory: directory).all().isEmpty)
    }
    
    @Test(
        "a name whose record holds no permission starts a new conversation with the invoke's own, and the log says so",
        .exclusive(.logSink)
    )
    func recordWithoutAPermissionIsNotTakenUp() async throws {
        // Given
        let directory = try temporary.make("unrecognized")
        let backend = TranscriptBackend()
        let sut = Self.agent(backend, directory)
        let name = try SessionName("narrowed")
        let settings = AgentSessionSettings(permission: "read", session: .named(name))
        
        // The session was held to reading.
        try temporary.write(
            """
            {"provider":"claude","handle":{"id":"S-1","established":true},"allowed":["files.read"],
             "permission_mode":"safe","created_at":"2026-11-20T09:00:00Z","used_at":"2026-11-20T09:00:00Z","turns":1,
             "compact":"auto","compactions":0,"needs_session_start":false,"needs_context_start":false}
            """,
            to: "unrecognized/narrowed.json"
        )
        
        // When
        let (reply, logged) = try await LogSinkCapture.capture("unrecognized") { capture in
            let reply = try await sut.withSession(settings) { .string(try await sut.send(prompt: "go")) }
            
            return (reply, capture.records(kind: "session.unrecognized"))
        }
        
        // Then
        let record = try #require(try await SessionStore(directory: directory).record(name))
        let told = logged.filter { record in record.payload["session"] == .string("narrowed") }
        
        #expect(reply == .string("go"))
        #expect(backend.invocations.elements.map(\.agent.permission) == ["read"])
        #expect(record.handle["id"] != .string("S-1"))
        #expect(record.permission == "read")
        #expect(record.turns == 1)
        #expect(told.count == 1)
        #expect(told.first?.payload["reason"]?.stringValue?.contains("permission") == true)
    }
    
    @Test("a record whose file does not read refuses the invoke, and is left as it is")
    func unreadableRecordRefusesTheInvoke() async throws {
        // Given
        let directory = try temporary.make("unreadable")
        let sut = Self.agent(TranscriptBackend(), directory)
        let settings = AgentSessionSettings(session: .named(try SessionName("kept")))
        
        // A folder stands where the record would.
        try temporary.make("unreadable/kept.json")
        
        // When
        let refusal = await #expect(throws: SessionStoreError.self) {
            _ = try await sut.withSession(settings) { .string(try await sut.send(prompt: "go")) }
        }
        
        // Then
        #expect(refusal?.message.contains("unreadable") == true, "\(refusal?.message ?? "")")
    }
    
    // MARK: - Public
    // MARK: - Private
    private static func agent(_ backend: any Backend, _ directory: URL) -> AgentService {
        AgentService(backend: backend, sessions: SessionStore(directory: directory))
    }
}
