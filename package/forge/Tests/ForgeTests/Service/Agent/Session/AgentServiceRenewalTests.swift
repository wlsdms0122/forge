//
//  AgentServiceRenewalTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/31/26.
//

@testable import Forge
import Foundation
import Testing
import Warp

@Suite("AgentService Renewal Tests")
struct AgentServiceRenewalTests {
    private struct UnavailableBackend: Backend {
        // MARK: - Property
        // MARK: - Initializer
        // MARK: - Public
        func openSession() -> any BackendSession { TranscriptBackend.Session(id: UUID().uuidString) }
        func record(of session: any BackendSession) throws -> JSONValue {
            guard let session = session as? TranscriptBackend.Session else { throw BackendSessionNotKept("bad") }
            
            return ["id": .string(session.id)]
        }
        func session(from record: JSONValue) throws -> any BackendSession {
            guard let id = record["id"]?.stringValue else { throw BackendSessionNotKept("bad") }
            
            return TranscriptBackend.Session(id: id)
        }
        func invoke(_ invocation: AgentInvocation) async throws -> BackendResponse {
            throw BackendUnavailable("provider down")
        }
        
        // MARK: - Private
    }
    
    private final class NonContinuablePermissionBackend: Backend, @unchecked Sendable {
        final class Session: BackendSession, @unchecked Sendable {
            // MARK: - Property
            let id: String
            var permission: String?
            
            // MARK: - Initializer
            init(id: String, permission: String? = nil) {
                self.id = id
                self.permission = permission
            }
            
            // MARK: - Public
            // MARK: - Private
        }
        
        // MARK: - Property
        // MARK: - Initializer
        // MARK: - Public
        func openSession() -> any BackendSession { Session(id: UUID().uuidString) }
        
        func record(of session: any BackendSession) throws -> JSONValue {
            guard let session = session as? Session else { throw BackendSessionNotKept("bad") }
            
            var fields: [String: JSONValue] = ["id": .string(session.id)]
            if let permission = session.permission { fields["permission"] = .string(permission) }
            
            return .object(fields)
        }
        
        func session(from record: JSONValue) throws -> any BackendSession {
            guard let id = record["id"]?.stringValue else { throw BackendSessionNotKept("bad") }
            
            return Session(id: id, permission: record["permission"]?.stringValue)
        }
        
        func canContinue(_ session: any BackendSession, with agent: Agent) throws -> Bool {
            guard let session = session as? Session else { return false }
            
            return session.permission == nil || session.permission == agent.permission
        }
        
        func invoke(_ invocation: AgentInvocation) async throws -> BackendResponse {
            let session = invocation.session as? Session
            session?.permission = invocation.agent.permission
            
            return BackendResponse(text: invocation.prompt, stdoutLength: invocation.prompt.count, durationMs: 1)
        }
        
        // MARK: - Private
    }
    
    private final class FixedSummaryBackend: Backend, @unchecked Sendable {
        // MARK: - Property
        private let summary: String
        
        // MARK: - Initializer
        init(summary: String) {
            self.summary = summary
        }
        
        // MARK: - Public
        func openSession() -> any BackendSession { TranscriptBackend.Session(id: UUID().uuidString) }
        func record(of session: any BackendSession) throws -> JSONValue {
            guard let session = session as? TranscriptBackend.Session else { throw BackendSessionNotKept("bad") }
            
            return ["id": .string(session.id)]
        }
        func session(from record: JSONValue) throws -> any BackendSession {
            guard let id = record["id"]?.stringValue else { throw BackendSessionNotKept("bad") }
            
            return TranscriptBackend.Session(id: id)
        }
        func invoke(_ invocation: AgentInvocation) async throws -> BackendResponse {
            let text = invocation.isSummaryRequest ? summary : "agent-reply-ok"
            
            return BackendResponse(text: text, stdoutLength: text.count, durationMs: 1)
        }
        
        // MARK: - Private
    }
    
    // MARK: - Property
    private let temporary = TemporaryDirectory("agent-renewal")
    private static let summaryCompaction = SummaryCompaction(request: "summarize")
    
    // MARK: - Initializer
    // MARK: - Test
    @Test("changing provider renews via self-summary, clears omitted effort, and sets context_start due")
    func crossProviderRenewalSelfSummaryClearsOmittedEffort() async throws {
        // Given
        let directory = try temporary.make("cross-self")
        let store = SessionStore(directory: directory)
        let first = TranscriptBackend()
        let second = TranscriptBackend()
        let sut = Self.service(["first": first, "second": second], sessions: store)
        let name = try SessionName("kept")
        let events = OrderedCollector<String>()
        
        let lifecycle = AgentSessionLifecycle(
            onSessionStart: { events.append("session_start") },
            onContextStart: { events.append("context_start") }
        )
        
        _ = try await sut.withSession(
            AgentSessionSettings(model: "first:large", effort: "high", permission: "write", session: .named(name)),
            lifecycle: lifecycle
        ) {
            .string(try await sut.send(prompt: "one"))
        }
        
        // When
        let reply = try await sut.withSession(
            AgentSessionSettings(model: "second:small", session: .named(name)),
            lifecycle: lifecycle
        ) {
            .string(try await sut.send(prompt: "two"))
        }
        
        // Then
        let record = try #require(try await store.record(name))
        let secondInvocation = try #require(second.invocations.elements.first)
        
        #expect(reply == .string(Self.summaryCompaction.opening("two", after: "one,summarize")))
        #expect(first.invocations.elements.map(\.isSummaryRequest) == [false, true])
        #expect(secondInvocation.agent.model?.displayName == "second:small")
        #expect(secondInvocation.agent.effort == nil)
        #expect(secondInvocation.agent.permission == "write")
        #expect(events.elements == ["session_start", "context_start", "context_start"])
        #expect(record.provider == "second")
        #expect(record.model == "second:small")
        #expect(record.effort == nil)
        #expect(record.permission == "write")
        #expect(record.turns == 2)
        #expect(record.compactions == 0)
    }
    
    @Test("changing provider falls back to journal when old provider fails with BackendUnavailable")
    func crossProviderFallsBackToJournalWhenOldProviderUnavailable() async throws {
        // Given
        let directory = try temporary.make("cross-fallback")
        let store = SessionStore(directory: directory)
        let first = TranscriptBackend()
        let second = TranscriptBackend()
        let name = try SessionName("kept")
        
        let initial = Self.service(["first": first, "second": second], sessions: store)
        
        _ = try await initial.withSession(AgentSessionSettings(model: "first:large", session: .named(name))) {
            .string(try await initial.send(prompt: "secret-work-alpha"))
        }
        
        // Replace `first` with one that fails with BackendUnavailable.
        let brokenFirst = UnavailableBackend()
        let sut = Self.service(["first": brokenFirst, "second": second], sessions: store)
        
        // When
        let reply = try await sut.withSession(AgentSessionSettings(model: "second:small", effort: "low", session: .named(name))) {
            .string(try await sut.send(prompt: "continue"))
        }
        
        // Then
        let record = try #require(try await store.record(name))
        let summaryInvocation = try #require(second.invocations.elements.first)
        let turnInvocation = try #require(second.invocations.elements.last)
        
        guard case let .string(replyText) = reply else {
            Issue.record("expected string reply")
            return
        }
        
        #expect(second.invocations.elements.map(\.isSummaryRequest) == [true, false])
        #expect(summaryInvocation.prompt.contains("<conversation>"))
        #expect(summaryInvocation.prompt.contains("secret-work-alpha"))
        #expect(turnInvocation.agent.effort == "low")
        #expect(replyText.contains("<summary>"))
        #expect(replyText.hasSuffix("\n\ncontinue"))
        #expect(record.provider == "second")
        #expect(record.effort == "low")
        #expect(record.turns == 2)
    }
    
    @Test("changing provider when old provider is removed from config falls back directly to journal")
    func crossProviderWhenOldProviderRemovedUsesJournal() async throws {
        // Given
        let directory = try temporary.make("removed-provider")
        let store = SessionStore(directory: directory)
        let first = TranscriptBackend()
        let second = TranscriptBackend()
        let name = try SessionName("kept")
        
        let initial = Self.service(["first": first], sessions: store)
        _ = try await initial.withSession(AgentSessionSettings(model: "first:large", session: .named(name))) {
            .string(try await initial.send(prompt: "earlier-note"))
        }
        
        let sut = Self.service(["second": second], sessions: store)
        
        // When
        let reply = try await sut.withSession(AgentSessionSettings(model: "second:small", session: .named(name))) {
            .string(try await sut.send(prompt: "next"))
        }
        
        // Then
        let record = try #require(try await store.record(name))
        
        guard case let .string(replyText) = reply else {
            Issue.record("expected string reply")
            return
        }
        
        #expect(second.invocations.elements.map(\.isSummaryRequest) == [true, false])
        #expect(second.invocations.elements.first?.prompt.contains("earlier-note") == true)
        #expect(replyText.contains("<summary>"))
        #expect(record.provider == "second")
        #expect(record.turns == 2)
    }
    
    @Test("failed renewal leaves existing session record and journal untouched")
    func failedRenewalKeepsRecordAndJournalIntact() async throws {
        // Given
        let directory = try temporary.make("atomic-fail")
        let store = SessionStore(directory: directory)
        let first = TranscriptBackend()
        let name = try SessionName("kept")
        
        let initial = Self.service(["first": first], sessions: store)
        _ = try await initial.withSession(AgentSessionSettings(model: "first:large", session: .named(name))) {
            .string(try await initial.send(prompt: "preserved-prompt"))
        }
        
        let beforeRecord = try #require(try await store.record(name))
        let beforeJournal = await store.readJournal(name)
        let sut = Self.service(["first": UnavailableBackend(), "second": UnavailableBackend()], sessions: store)
        
        // When
        await #expect(throws: BackendUnavailable.self) {
            _ = try await sut.withSession(AgentSessionSettings(model: "second:small", session: .named(name))) {
                .string(try await sut.send(prompt: "next"))
            }
        }
        
        // Then
        let afterRecord = try #require(try await store.record(name))
        let afterJournal = await store.readJournal(name)
        
        #expect(afterRecord == beforeRecord)
        #expect(afterJournal == beforeJournal)
    }
    
    @Test("backend that cannot continue a handle renews via journal onto a fresh handle")
    func nonContinuableHandleTriggersRenewal() async throws {
        // Given
        let directory = try temporary.make("non-continuable")
        let store = SessionStore(directory: directory)
        let backend = NonContinuablePermissionBackend()
        let sut = Self.service(["agy": backend], sessions: store)
        let name = try SessionName("kept")
        
        _ = try await sut.withSession(AgentSessionSettings(model: "agy", permission: "a", session: .named(name))) {
            .string(try await sut.send(prompt: "first-turn"))
        }
        let before = try #require(try await store.record(name))
        
        // When
        let reply = try await sut.withSession(AgentSessionSettings(model: "agy", permission: "b", session: .named(name))) {
            .string(try await sut.send(prompt: "second-turn"))
        }
        
        // Then
        let after = try #require(try await store.record(name))
        
        guard case let .string(replyText) = reply else {
            Issue.record("expected string reply")
            return
        }
        
        #expect(after.handle != before.handle)
        #expect(after.permission == "b")
        #expect(replyText.contains("<summary>"))
        #expect(replyText.hasSuffix("\n\nsecond-turn"))
    }
    
    @Test("renewal with an empty journal starts a fresh empty session with both events due")
    func renewalWithEmptyJournalStartsFresh() async throws {
        // Given
        let directory = try temporary.make("empty-journal")
        let store = SessionStore(directory: directory)
        let first = TranscriptBackend()
        let second = TranscriptBackend()
        let name = try SessionName("kept")
        let events = OrderedCollector<String>()
        let lifecycle = AgentSessionLifecycle(
            onSessionStart: { events.append("session_start") },
            onContextStart: { events.append("context_start") }
        )
        
        let initial = Self.service(["first": first], sessions: store)
        _ = try await initial.withSession(AgentSessionSettings(model: "first:large", session: .named(name)), lifecycle: lifecycle) {
            .string(try await initial.send(prompt: "old"))
        }
        
        // Simulate an upgraded record without a journal file.
        await store.deleteJournal(name)
        let sut = Self.service(["second": second], sessions: store)
        
        // When
        let reply = try await sut.withSession(AgentSessionSettings(model: "second:small", session: .named(name)), lifecycle: lifecycle) {
            .string(try await sut.send(prompt: "fresh"))
        }
        
        // Then
        let record = try #require(try await store.record(name))
        
        #expect(reply == .string("fresh"))
        #expect(events.elements == ["session_start", "context_start", "session_start", "context_start"])
        #expect(record.provider == "second")
        #expect(record.turns == 1)
    }
    
    @Test("failed self-summary with an empty journal rethrows and leaves a live session record intact")
    func selfSummaryFailureWithEmptyJournalPreservesLiveSession() async throws {
        // Given
        let directory = try temporary.make("empty-journal-live-origin")
        let store = SessionStore(directory: directory)
        let first = TranscriptBackend()
        let second = TranscriptBackend()
        let name = try SessionName("kept")
        
        let initial = Self.service(["first": first], sessions: store)
        _ = try await initial.withSession(AgentSessionSettings(model: "first:large", session: .named(name))) {
            .string(try await initial.send(prompt: "remember-this"))
        }
        
        // Simulate an upgraded session without a journal whose old provider now fails.
        let beforeRecord = try #require(try await store.record(name))
        await store.deleteJournal(name)
        let sut = Self.service(["first": UnavailableBackend(), "second": second], sessions: store)
        
        // When
        var thrown: (any Error)?
        
        do {
            _ = try await sut.withSession(AgentSessionSettings(model: "second:small", session: .named(name))) {
                .string(try await sut.send(prompt: "next"))
            }
        } catch {
            thrown = error
        }
        
        // Then
        let afterRecord = try #require(try await store.record(name))
        
        #expect(thrown is BackendUnavailable)
        #expect(afterRecord == beforeRecord)
        #expect(second.invocations.elements.isEmpty)
    }
    
    @Test("lost old conversation with empty journal renews once across multiple turns in a provider switch")
    func lostOriginWithEmptyJournalRenewsOnceAcrossMultipleTurns() async throws {
        // Given
        let directory = try temporary.make("lost-origin-empty-journal-multi-turn")
        let store = SessionStore(directory: directory)
        let first = TranscriptBackend()
        let second = TranscriptBackend()
        let name = try SessionName("kept")
        let sut = Self.service(["first": first, "second": second], sessions: store)
        
        _ = try await sut.withSession(AgentSessionSettings(model: "first:large", session: .named(name))) {
            .string(try await sut.send(prompt: "before"))
        }
        
        first.forgetAll()
        await store.deleteJournal(name)
        
        // When
        let reply = try await sut.withSession(AgentSessionSettings(model: "second:small", session: .named(name))) {
            _ = try await sut.send(prompt: "one")
            
            return .string(try await sut.send(prompt: "two"))
        }
        
        // Then
        let record = try #require(try await store.record(name))
        let sessionIDs = Set(
            second.invocations.elements.compactMap { invocation in
                (invocation.session as? TranscriptBackend.Session)?.id
            }
        )
        
        #expect(reply == .string("one,two"))
        #expect(second.invocations.elements.count == 2)
        #expect(sessionIDs.count == 1)
        #expect(record.provider == "second")
        #expect(record.turns == 2)
    }
    
    @Test("logging interceptor never writes journal prompts, summary responses, or prepended summaries", .exclusive(.logSink))
    func loggingInterceptorRedactsSummaryAndJournalText() async throws {
        // Given
        let directory = try temporary.make("redact-log")
        let store = SessionStore(directory: directory)
        let first = TranscriptBackend()
        let second = FixedSummaryBackend(summary: "<summary>TOP-SECRET-SUMMARY-777</summary>")
        let name = try SessionName("kept")
        
        let initial = AgentService(
            executor: AgentExecutor(preInterceptors: [LoggingInterceptor()], postInterceptors: [LoggingInterceptor()], errorInterceptors: [LoggingInterceptor()]),
            sessions: store,
            configuration: {
                InvokeConfiguration(
                    backends: BackendRegistry(["first": first]),
                    compaction: CompactionSettings(summary: Self.summaryCompaction)
                )
            }
        )
        _ = try await initial.withSession(AgentSessionSettings(model: "first:large", session: .named(name))) {
            .string(try await initial.send(prompt: "TOP-SECRET-JOURNAL-888"))
        }
        
        let sut = AgentService(
            executor: AgentExecutor(preInterceptors: [LoggingInterceptor()], postInterceptors: [LoggingInterceptor()], errorInterceptors: [LoggingInterceptor()]),
            sessions: store,
            configuration: {
                InvokeConfiguration(
                    backends: BackendRegistry(["second": second]),
                    compaction: CompactionSettings(summary: Self.summaryCompaction)
                )
            }
        )
        
        // When
        let logText = try await LogSinkCapture.capture("redact-log") { capture in
            _ = try await sut.withSession(AgentSessionSettings(model: "second:small", session: .named(name))) {
                .string(try await sut.send(prompt: "normal-user-prompt"))
            }
            
            return (try? String(contentsOf: capture.url, encoding: .utf8)) ?? ""
        }
        
        // Then
        #expect(!logText.contains("TOP-SECRET-SUMMARY-777"))
        #expect(!logText.contains("TOP-SECRET-JOURNAL-888"))
        #expect(logText.contains("normal-user-prompt"))
    }
    
    @Test("contextAdded lands in the session journal through Claude, Codex, and Antigravity tool hooks")
    func contextAddedRecordedAcrossClaudeCodexAndAntigravityHooks() async throws {
        // Given
        let directory = try temporary.make("hook-context")
        let journal = SessionJournal(sessionsDirectory: directory)
        let lifecycle = AgentSessionLifecycle(onToolEnd: { _, _, add in
            await add(AddedContext(invoke: UUID(), text: "letter-from-hook"))
        })
        let claudeName = try SessionName("hook/claude")
        let codexName = try SessionName("hook/codex")
        let agyName = try SessionName("hook/agy")
        
        // When
        let claudeLoop = ToolEventLoop(lifecycle: lifecycle, slots: FreeStepSlot()) { _ in }
        _ = try await claudeLoop.run(telling: { event in
            try? journal.append(SessionJournal.entry(for: event), for: claudeName)
        }, { toolCalls, _ in
            let toolCalls = try #require(toolCalls)
            let hook = ClaudeToolHook(toolCalls: toolCalls)
            _ = await hook.answer([
                "hook_event_name": "PreToolUse",
                "tool_use_id": "c1",
                "tool_name": "Bash",
                "tool_input": ["command": "echo hi"]
            ])
            _ = await hook.answer([
                "hook_event_name": "PostToolUse",
                "tool_use_id": "c1",
                "tool_name": "Bash",
                "tool_input": ["command": "echo hi"],
                "tool_response": "hi"
            ])
            
            return AgentInvocationResult(text: "ok", durationMs: 1)
        })
        
        let codexLoop = ToolEventLoop(lifecycle: lifecycle, slots: FreeStepSlot()) { _ in }
        _ = try await codexLoop.run(telling: { event in
            try? journal.append(SessionJournal.entry(for: event), for: codexName)
        }, { toolCalls, onEvent in
            let toolCalls = try #require(toolCalls)
            let hook = CodexToolHook(toolCalls: toolCalls, terminator: SubprocessTerminator(), onEvent: onEvent)
            _ = await hook.answer([
                "hook_event_name": "PreToolUse",
                "tool_use_id": "x1",
                "tool_name": "Bash",
                "tool_input": ["command": "echo hi"]
            ])
            _ = await hook.answer([
                "hook_event_name": "PostToolUse",
                "tool_use_id": "x1",
                "tool_name": "Bash",
                "tool_response": "hi"
            ])
            
            return AgentInvocationResult(text: "ok", durationMs: 1)
        })
        
        let agyLoop = ToolEventLoop(lifecycle: lifecycle, slots: FreeStepSlot()) { _ in }
        _ = try await agyLoop.run(telling: { event in
            try? journal.append(SessionJournal.entry(for: event), for: agyName)
        }, { toolCalls, onEvent in
            let toolCalls = try #require(toolCalls)
            let hook = AntigravityToolHook(toolCalls: toolCalls, terminator: SubprocessTerminator(), onEvent: onEvent)
            _ = await hook.answer([
                "hookEventName": "PreToolUse",
                "conversationId": "conv-1",
                "rootConversationId": "conv-1",
                "stepIdx": 1,
                "toolCall": ["name": "run_command", "args": ["CommandLine": "echo hi"]]
            ])
            _ = await hook.answer([
                "hookEventName": "PostToolUse",
                "conversationId": "conv-1",
                "rootConversationId": "conv-1",
                "stepIdx": 1,
                "toolCall": ["name": "run_command", "args": ["CommandLine": "echo hi"]],
                "result": "hi"
            ])
            _ = await hook.answer([
                "hookEventName": "PreInvocation",
                "conversationId": "conv-1"
            ])
            
            return AgentInvocationResult(text: "ok", durationMs: 1)
        })
        
        // Then
        for name in [claudeName, codexName, agyName] {
            let entries = journal.read(name)
            let added = entries.compactMap { entry -> String? in
                guard case let .contextAdded(_, _, text) = entry else { return nil }
                
                return text
            }
            
            #expect(added == ["letter-from-hook"], "missing contextAdded for \(name.rawValue)")
        }
    }
    
    // MARK: - Public
    // MARK: - Private
    private static func service(
        _ backends: [String: any Backend],
        sessions: SessionStore
    ) -> AgentService {
        AgentService(
            backends: BackendRegistry(backends),
            sessions: sessions,
            compaction: CompactionSettings(summary: summaryCompaction)
        )
    }
}
