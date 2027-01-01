//
//  AgentServiceLifecycleTests.swift
//  ForgeTests
//
//  Created by JSilver on 11/22/26.
//

@testable import Forge
import Foundation
import Testing
import Warp

@Suite("AgentService Lifecycle Tests")
struct AgentServiceLifecycleTests {
    // MARK: - Property
    private let temporary = TemporaryDirectory("agentservice-lifecycle")
    
    // MARK: - Initializer
    // MARK: - Lifecycle
    // MARK: - Test
    @Test("the context of a new session starts once, before its first turn")
    func newSessionIsSetUpBeforeItsFirstTurn() async throws {
        // Given
        let sut = Self.agent(TranscriptBackend(), try temporary.make("new"))
        
        // When
        let reply = try await sut.withSession(AgentSessionSettings(), lifecycle: Self.boot(sut)) {
            _ = try await sut.send(prompt: "one")
            
            return .string(try await sut.send(prompt: "two"))
        }
        
        // Then
        #expect(reply == .string("boot,one,two"))
    }
    
    @Test("the context of a kept session that started does not start again")
    func keptSessionIsNotSetUpAgain() async throws {
        // Given
        let directory = try temporary.make("kept")
        let sut = Self.agent(TranscriptBackend(), directory)
        let name = try SessionName("kept")
        let settings = AgentSessionSettings(session: .named(name))
        
        _ = try await sut.withSession(settings, lifecycle: Self.boot(sut)) { .string(try await sut.send(prompt: "one")) }
        
        // When
        let reply = try await sut.withSession(settings, lifecycle: Self.boot(sut)) {
            .string(try await sut.send(prompt: "two"))
        }
        
        // Then
        #expect(reply == .string("boot,one,two"))
        #expect(try await SessionStore(directory: directory).record(name)?.needsContextStart == false)
    }
    
    @Test("a session an invoke without a context start handler used stays in need of one")
    func sessionUsedWithoutASetupStaysInNeedOfOne() async throws {
        // Given
        let directory = try temporary.make("later")
        let sut = Self.agent(TranscriptBackend(), directory)
        let name = try SessionName("kept")
        let settings = AgentSessionSettings(session: .named(name))
        
        _ = try await sut.withSession(settings, lifecycle: AgentSessionLifecycle()) { .string(try await sut.send(prompt: "one")) }
        
        let needsContextStart = try await SessionStore(directory: directory).record(name)?.needsContextStart
        
        // When
        let reply = try await sut.withSession(settings, lifecycle: Self.boot(sut)) {
            .string(try await sut.send(prompt: "two"))
        }
        
        // Then
        #expect(needsContextStart == true)
        #expect(reply == .string("one,boot,two"))
    }
    
    @Test("the context of a session the daemon compacted starts again before the turn")
    func compactedSessionIsSetUpAgain() async throws {
        // Given
        let backend = TranscriptBackend()
        let sut = Self.agent(backend, try temporary.make("compacted"), contextLimit: 2500)
        let settings = AgentSessionSettings(session: .named(try SessionName("kept")))
        
        _ = try await sut.withSession(settings, lifecycle: Self.boot(sut)) {
            _ = try await sut.send(prompt: "one")
            
            return .string(try await sut.send(prompt: "two"))
        }
        
        // When
        let reply = try await sut.withSession(settings, lifecycle: Self.boot(sut)) {
            .string(try await sut.send(prompt: "three"))
        }
        
        // Then
        #expect(reply == .string("…,boot,three"))
    }
    
    @Test("the context of a session compacted during a turn starts again before the next")
    func sessionTheBackendCompactedIsSetUpAgain() async throws {
        // Given
        let sut = Self.agent(TranscriptBackend(overflowingPrompt: "one"), try temporary.make("overflow"))
        
        // When
        let reply = try await sut.withSession(AgentSessionSettings(), lifecycle: Self.boot(sut)) {
            _ = try await sut.send(prompt: "one")
            
            return .string(try await sut.send(prompt: "two"))
        }
        
        // Then
        #expect(reply == .string("boot,one,boot,two"))
    }
    
    @Test("the context of a kept session that starts a new conversation starts again")
    func renewedSessionIsSetUpAgain() async throws {
        // Given
        let backend = TranscriptBackend()
        let sut = Self.agent(backend, try temporary.make("renewed"))
        let settings = AgentSessionSettings(session: .named(try SessionName("kept")))
        
        _ = try await sut.withSession(settings, lifecycle: Self.boot(sut)) { .string(try await sut.send(prompt: "one")) }
        backend.forgetAll()
        
        // When
        let reply = try await sut.withSession(settings, lifecycle: Self.boot(sut)) {
            .string(try await sut.send(prompt: "two"))
        }
        
        // Then
        guard case let .string(text) = reply else {
            Issue.record("expected string reply")
            return
        }
        
        #expect(text.contains("<summary>"))
        #expect(text.hasSuffix("\n\nboot,two"))
    }
    
    @Test("a context start handler that fails leaves the session in need of one")
    func failedSetupLeavesTheSessionInNeedOfOne() async throws {
        // Given
        let directory = try temporary.make("failed")
        let sut = Self.agent(TranscriptBackend(), directory)
        let name = try SessionName("kept")
        let settings = AgentSessionSettings(session: .named(name))
        
        await #expect(throws: CancellationError.self) {
            _ = try await sut.withSession(
                settings,
                lifecycle: AgentSessionLifecycle(onContextStart: {
                    _ = try await sut.send(prompt: "half")
                    
                    throw CancellationError()
                })
            ) {
                .string(try await sut.send(prompt: "never"))
            }
        }
        
        // When
        let reply = try await sut.withSession(settings, lifecycle: Self.boot(sut)) {
            .string(try await sut.send(prompt: "one"))
        }
        
        // Then
        #expect(reply == .string("half,boot,one"))
    }
    
    @Test("an invoke that joins a session runs the handlers of the invoke that holds it")
    func joiningInvokeInheritsTheSetup() async throws {
        // Given
        let sut = Self.agent(TranscriptBackend(overflowingPrompt: "one"), try temporary.make("joined"))
        
        // When
        let reply = try await sut.withSession(AgentSessionSettings(), lifecycle: Self.boot(sut)) {
            _ = try await sut.send(prompt: "one")
            
            return try await sut.withSession(AgentSessionSettings(session: .shared), lifecycle: AgentSessionLifecycle()) {
                .string(try await sut.send(prompt: "two"))
            }
        }
        
        // Then
        #expect(reply == .string("boot,one,boot,two"))
    }
    
    @Test("an invoke that joins a session with a handler of its own runs it after the one of the invoke that holds it")
    func joiningInvokeRunsItsOwnSetupAfterTheHoldingOne() async throws {
        // Given
        let sut = Self.agent(TranscriptBackend(overflowingPrompt: "one"), try temporary.make("own"))
        
        // When
        let reply = try await sut.withSession(AgentSessionSettings(), lifecycle: Self.boot(sut)) {
            _ = try await sut.send(prompt: "one")
            
            return try await sut.withSession(
                AgentSessionSettings(session: .shared),
                lifecycle: AgentSessionLifecycle(onContextStart: { _ = try await sut.send(prompt: "reboot") })
            ) {
                .string(try await sut.send(prompt: "two"))
            }
        }
        
        // Then
        #expect(reply == .string("boot,one,boot,reboot,two"))
    }
    
    @Test("a handler runs holding no step slot, and its turns and a compaction each take one")
    func setupRunsHoldingNoStepSlot() async throws {
        // Given
        let sut = Self.agent(TranscriptBackend(), try temporary.make("slot"), contextLimit: 1500)
        let slots = SingleStepSlot()
        let boot: @Sendable () async throws -> Void = { _ = try await sut.send(prompt: "boot", slots: slots) }
        
        let settings = AgentSessionSettings(session: .named(try SessionName("kept")))
        
        _ = try await sut.withSession(settings, lifecycle: AgentSessionLifecycle(onContextStart: boot)) {
            .string(try await sut.send(prompt: "one", slots: slots))
        }
        
        // When
        let reply = try await sut.withSession(settings, lifecycle: AgentSessionLifecycle(onContextStart: boot)) {
            .string(try await sut.send(prompt: "two", slots: slots))
        }
        
        // Then
        #expect(reply == .string("…,boot,two"))
        #expect(slots.taken == 5)
    }
    
    @Test("a compaction during a context start handler leaves the session in need of another")
    func compactionDuringASetupLeavesTheSessionInNeedOfAnother() async throws {
        // Given
        let sut = Self.agent(TranscriptBackend(overflowingPrompt: "boot"), try temporary.make("during"))
        
        // When
        let reply = try await sut.withSession(AgentSessionSettings(), lifecycle: Self.boot(sut)) {
            _ = try await sut.send(prompt: "one")
            
            return .string(try await sut.send(prompt: "two"))
        }
        
        // Then
        #expect(reply == .string("boot,one,boot,two"))
    }
    
    @Test("an invoke that names a session held around another session inherits its handlers")
    func invokeNamingASessionHeldAroundAnotherInheritsItsSetup() async throws {
        // Given
        let sut = Self.agent(TranscriptBackend(), try temporary.make("around"))
        let outer = AgentSessionSettings(session: .named(try SessionName("outer")))
        
        // When
        let reply = try await sut.withSession(outer, lifecycle: Self.boot(sut)) {
            try await sut.withSession(AgentSessionSettings(session: .named(try SessionName("inner"))), lifecycle: AgentSessionLifecycle()) {
                try await sut.withSession(outer, lifecycle: AgentSessionLifecycle()) {
                    .string(try await sut.send(prompt: "one"))
                }
            }
        }
        
        // Then
        #expect(reply == .string("boot,one"))
    }
    
    @Test("a context start handler that finds the conversation gone builds its context once, in the new one")
    func setupThatFindsTheConversationGoneRunsOnce() async throws {
        // Given
        let backend = TranscriptBackend()
        let sut = Self.agent(backend, try temporary.make("gone"))
        let settings = AgentSessionSettings(session: .named(try SessionName("kept")))
        
        _ = try await sut.withSession(settings, lifecycle: AgentSessionLifecycle()) { .string(try await sut.send(prompt: "zero")) }
        backend.forgetAll()
        
        // When
        let reply = try await sut.withSession(settings, lifecycle: Self.boot(sut)) {
            _ = try await sut.send(prompt: "one")
            
            return .string(try await sut.send(prompt: "two"))
        }
        
        // Then
        guard case let .string(text) = reply else {
            Issue.record("expected string reply")
            return
        }
        
        #expect(text.contains("<summary>"))
        #expect(text.hasSuffix("\n\nboot,one,two"))
    }
    
    @Test("a handler that sends no turn leaves a conversation that is gone to start over at the invoke's first turn")
    func handlerWithoutATurnLeavesALostConversationToStartOver() async throws {
        // Given
        let backend = TranscriptBackend()
        let sut = Self.agent(backend, try temporary.make("gone-turnless"))
        let settings = AgentSessionSettings(session: .named(try SessionName("kept")))
        let events = OrderedCollector<String>()
        
        _ = try await sut.withSession(settings, lifecycle: AgentSessionLifecycle()) { .string(try await sut.send(prompt: "zero")) }
        backend.forgetAll()
        
        // When
        let reply = try await sut.withSession(
            settings,
            lifecycle: AgentSessionLifecycle(onContextStart: { events.append("context") })
        ) {
            .string(try await sut.send(prompt: "one"))
        }
        
        // Then
        guard case let .string(text) = reply else {
            Issue.record("expected string reply")
            return
        }
        
        #expect(text.contains("<summary>"))
        #expect(text.hasSuffix("\n\none"))
        // The new conversation holds none of the context built for the one that was gone.
        #expect(events.elements == ["context", "context"])
    }
    
    @Test("a handler that ran stays on record when the turn after it fails")
    func finishedSetupStaysOnRecordWhenTheTurnFails() async throws {
        // Given
        let directory = try temporary.make("turnfails")
        let sut = Self.agent(TranscriptBackend(), directory)
        let name = try SessionName("kept")
        let slots = SingleStepSlot()
        
        // When
        await #expect(throws: SingleStepSlot.Taken.self) {
            _ = try await sut.withSession(AgentSessionSettings(session: .named(name)), lifecycle: Self.boot(sut)) {
                // The turn asks for a slot already taken, so it fails after its handler ran.
                try await slots.withStepSlot {
                    .string(try await sut.send(prompt: "one", slots: slots))
                }
            }
        }
        
        // Then
        let record = try #require(try await SessionStore(directory: directory).record(name))
        
        #expect(record.turns == 1)
        #expect(record.needsContextStart == false)
    }
    
    @Test("a session start handler that ran does not run again when the context start handler after it fails")
    func finishedSessionStartStaysOnRecordWhenTheContextStartFails() async throws {
        // Given
        let sut = Self.agent(TranscriptBackend(), try temporary.make("context-fails"))
        let settings = AgentSessionSettings(session: .named(try SessionName("kept")))
        
        await #expect(throws: CancellationError.self) {
            _ = try await sut.withSession(
                settings,
                lifecycle: AgentSessionLifecycle(
                    onSessionStart: { _ = try await sut.send(prompt: "greet") },
                    onContextStart: { throw CancellationError() }
                )
            ) {
                .string(try await sut.send(prompt: "never"))
            }
        }
        
        // When
        let reply = try await sut.withSession(settings, lifecycle: Self.greetAndBoot(sut)) {
            .string(try await sut.send(prompt: "one"))
        }
        
        // Then
        #expect(reply == .string("greet,boot,one"))
    }
    
    @Test("a new session starts once, before its context does")
    func newSessionStartsOnceBeforeItsContext() async throws {
        // Given
        let sut = Self.agent(TranscriptBackend(), try temporary.make("session-start"))
        
        // When
        let reply = try await sut.withSession(AgentSessionSettings(), lifecycle: Self.greetAndBoot(sut)) {
            _ = try await sut.send(prompt: "one")
            
            return .string(try await sut.send(prompt: "two"))
        }
        
        // Then
        #expect(reply == .string("greet,boot,one,two"))
    }
    
    @Test("a kept session that started does not start again, compacted or not")
    func keptSessionThatStartedDoesNotStartAgain() async throws {
        // Given
        let directory = try temporary.make("session-kept")
        let sut = Self.agent(TranscriptBackend(), directory, contextLimit: 2500)
        let name = try SessionName("kept")
        let settings = AgentSessionSettings(session: .named(name))
        
        _ = try await sut.withSession(settings, lifecycle: Self.greetAndBoot(sut)) {
            .string(try await sut.send(prompt: "one"))
        }
        
        // When
        let reply = try await sut.withSession(settings, lifecycle: Self.greetAndBoot(sut)) {
            .string(try await sut.send(prompt: "two"))
        }
        
        // Then
        let record = try #require(try await SessionStore(directory: directory).record(name))
        
        #expect(reply == .string("…,boot,two"))
        #expect(record.needsSessionStart == false)
        #expect(record.compactions == 1)
    }
    
    @Test("a kept session whose conversation was gone renews with context_start, or runs session_start when journal is empty")
    func keptSessionWhoseConversationWasGoneStartsAgain() async throws {
        // Given
        let directory = try temporary.make("session-lost")
        let store = SessionStore(directory: directory)
        let backend = TranscriptBackend()
        let sut = AgentService(backend: backend, sessions: store)
        let name = try SessionName("kept")
        let settings = AgentSessionSettings(session: .named(name))
        
        _ = try await sut.withSession(settings, lifecycle: Self.greetAndBoot(sut)) {
            .string(try await sut.send(prompt: "one"))
        }
        backend.forgetAll()
        
        // When (journal present)
        let renewed = try await sut.withSession(settings, lifecycle: Self.greetAndBoot(sut)) {
            .string(try await sut.send(prompt: "two"))
        }
        
        // When (empty journal)
        await store.deleteJournal(name)
        backend.forgetAll()
        let restarted = try await sut.withSession(settings, lifecycle: Self.greetAndBoot(sut)) {
            .string(try await sut.send(prompt: "three"))
        }
        
        // Then
        guard case let .string(renewedText) = renewed else {
            Issue.record("expected string reply")
            return
        }
        
        #expect(renewedText.contains("<summary>"))
        #expect(renewedText.hasSuffix("\n\nboot,two"))
        #expect(restarted == .string("greet,boot,three"))
    }
    
    @Test("a conversation a context start handler finds gone renews cleanly, or starts the session first when journal is empty")
    func conversationAContextStartFindsGoneStartsTheSessionFirst() async throws {
        // Given
        let directory = try temporary.make("context-lost")
        let store = SessionStore(directory: directory)
        let backend = TranscriptBackend()
        let sut = AgentService(backend: backend, sessions: store)
        let name = try SessionName("kept")
        let settings = AgentSessionSettings(session: .named(name))
        let greet = AgentSessionLifecycle(onSessionStart: { _ = try await sut.send(prompt: "greet") })
        
        _ = try await sut.withSession(settings, lifecycle: greet) { .string(try await sut.send(prompt: "one")) }
        backend.forgetAll()
        
        // When (journal present)
        let renewed = try await sut.withSession(settings, lifecycle: Self.greetAndBoot(sut)) {
            .string(try await sut.send(prompt: "two"))
        }
        let record = try #require(try await store.record(name))
        
        // When (empty journal)
        let emptyDirectory = try temporary.make("context-lost-empty")
        let emptyStore = SessionStore(directory: emptyDirectory)
        let emptyBackend = TranscriptBackend()
        let emptySut = AgentService(backend: emptyBackend, sessions: emptyStore)
        let emptyGreet = AgentSessionLifecycle(onSessionStart: { _ = try await emptySut.send(prompt: "greet") })
        
        _ = try await emptySut.withSession(settings, lifecycle: emptyGreet) { .string(try await emptySut.send(prompt: "one")) }
        await emptyStore.deleteJournal(name)
        emptyBackend.forgetAll()
        
        let restarted = try await emptySut.withSession(settings, lifecycle: Self.greetAndBoot(emptySut)) {
            .string(try await emptySut.send(prompt: "two"))
        }
        let emptyRecord = try #require(try await emptyStore.record(name))
        
        // Then
        guard case let .string(renewedText) = renewed else {
            Issue.record("expected string reply")
            return
        }
        
        #expect(renewedText.contains("<summary>"))
        #expect(renewedText.hasSuffix("\n\nboot,two"))
        #expect(record.due.isEmpty)
        #expect(restarted == .string("greet,boot,two"))
        #expect(emptyRecord.due.isEmpty)
    }
    
    @Test("a session an invoke without a session start handler used stays in need of one")
    func sessionWithoutASessionStartHandlerStaysInNeedOfOne() async throws {
        // Given
        let directory = try temporary.make("session-unstarted")
        let sut = Self.agent(TranscriptBackend(), directory)
        let name = try SessionName("kept")
        let settings = AgentSessionSettings(session: .named(name))
        
        _ = try await sut.withSession(settings, lifecycle: Self.boot(sut)) {
            .string(try await sut.send(prompt: "one"))
        }
        
        let needsSessionStart = try await SessionStore(directory: directory).record(name)?.needsSessionStart
        
        // When
        let reply = try await sut.withSession(settings, lifecycle: Self.greetAndBoot(sut)) {
            .string(try await sut.send(prompt: "two"))
        }
        
        // Then
        #expect(needsSessionStart == true)
        #expect(reply == .string("boot,one,greet,two"))
    }
    
    @Test("a session start handler that fails leaves the session in need of one")
    func sessionStartHandlerThatFailsLeavesTheSessionInNeedOfOne() async throws {
        // Given
        let directory = try temporary.make("session-failed")
        let sut = Self.agent(TranscriptBackend(), directory)
        let name = try SessionName("kept")
        let settings = AgentSessionSettings(session: .named(name))
        
        await #expect(throws: CancellationError.self) {
            _ = try await sut.withSession(
                settings,
                lifecycle: AgentSessionLifecycle(onSessionStart: {
                    _ = try await sut.send(prompt: "half")
                    
                    throw CancellationError()
                })
            ) {
                .string(try await sut.send(prompt: "never"))
            }
        }
        
        // When
        let record = try #require(try await SessionStore(directory: directory).record(name))
        
        // Then
        #expect(record.needsSessionStart)
        #expect(record.needsContextStart)
        #expect(record.turns == 1)
    }
    
    @Test("the handlers of a turn's events run around every turn of the body, after the session's")
    func turnHandlersRunAroundEveryTurnOfTheBody() async throws {
        // Given
        let sut = Self.agent(TranscriptBackend(), try temporary.make("turn-events"))
        let events = OrderedCollector<String>()
        let lifecycle = AgentSessionLifecycle(
            onContextStart: {
                events.append("context")
                _ = try await sut.send(prompt: "boot")
            },
            onTurnStart: { prompt in events.append("start \(prompt)") },
            onTurnEnd: { turn in events.append("end \(turn.prompt) \(turn.isFailed): \(turn.text)") }
        )
        
        // When
        _ = try await sut.withSession(AgentSessionSettings(), lifecycle: lifecycle) {
            _ = try await sut.send(prompt: "one")
            
            return .string(try await sut.send(prompt: "two"))
        }
        
        // Then
        #expect(
            events.elements == [
                "context",
                "start one",
                "end one false: boot,one",
                "start two",
                "end two false: boot,one,two"
            ]
        )
    }
    
    @Test("the turns a turn's handler sends are turns of the session and call for no handler")
    func turnsOfATurnHandlerCallForNoHandler() async throws {
        // Given
        let sut = Self.agent(TranscriptBackend(), try temporary.make("turn-handler-turns"))
        let events = OrderedCollector<String>()
        let lifecycle = AgentSessionLifecycle(
            onTurnStart: { prompt in
                events.append("start \(prompt)")
                _ = try await sut.send(prompt: "before")
            },
            onTurnEnd: { turn in
                events.append("end \(turn.prompt)")
                _ = try await sut.send(prompt: "after")
            }
        )
        
        // When
        let reply = try await sut.withSession(AgentSessionSettings(), lifecycle: lifecycle) {
            _ = try await sut.send(prompt: "one")
            
            return .string(try await sut.send(prompt: "two"))
        }
        
        // Then
        #expect(reply == .string("before,one,after,before,two"))
        #expect(events.elements == ["start one", "end one", "start two", "end two"])
    }
    
    @Test("a turn that fails calls its end handler with the failure, and fails as it did")
    func failedTurnCallsItsEndHandler() async throws {
        // Given
        let sut = Self.agent(TranscriptBackend(), try temporary.make("turn-fails"))
        let slots = SingleStepSlot()
        let turns = OrderedCollector<AgentTurn>()
        let lifecycle = AgentSessionLifecycle(
            onTurnEnd: { turn in
                turns.append(turn)
                
                throw CancellationError()
            }
        )
        
        // When
        await #expect(throws: SingleStepSlot.Taken.self) {
            _ = try await sut.withSession(AgentSessionSettings(), lifecycle: lifecycle) {
                // The turn asks for a slot already taken.
                try await slots.withStepSlot {
                    .string(try await sut.send(prompt: "one", slots: slots))
                }
            }
        }
        
        // Then
        #expect(turns.elements.map(\.prompt) == ["one"])
        #expect(turns.elements.map(\.isFailed) == [true])
    }
    
    @Test("a turn start handler that fails fails the turn before it goes, and its end is called with the failure")
    func turnStartHandlerThatFailsFailsTheTurnBeforeItGoes() async throws {
        // Given
        let backend = TranscriptBackend()
        let sut = Self.agent(backend, try temporary.make("turn-start-fails"))
        let ended = OrderedCollector<AgentTurn>()
        let lifecycle = AgentSessionLifecycle(
            onTurnStart: { prompt in
                guard prompt != "refused" else { throw CancellationError() }
            },
            onTurnEnd: { turn in ended.append(turn) }
        )
        
        // When
        let reply = try await sut.withSession(AgentSessionSettings(), lifecycle: lifecycle) {
            await #expect(throws: CancellationError.self) { _ = try await sut.send(prompt: "refused") }
            
            return .string(try await sut.send(prompt: "one"))
        }
        
        // Then
        #expect(reply == .string("one"))
        #expect(ended.elements.map(\.prompt) == ["refused", "one"])
        #expect(ended.elements.map(\.isFailed) == [true, false])
    }
    
    @Test("an invoke that joins a session calls the turn handlers of the invoke that holds it")
    func joiningInvokeCallsTheTurnHandlersOfTheInvokeThatHoldsTheSession() async throws {
        // Given
        let sut = Self.agent(TranscriptBackend(), try temporary.make("turn-joins"))
        let started = OrderedCollector<String>()
        let lifecycle = AgentSessionLifecycle(onTurnStart: { prompt in started.append(prompt) })
        
        // When
        _ = try await sut.withSession(AgentSessionSettings(), lifecycle: lifecycle) {
            try await sut.withSession(AgentSessionSettings(session: .shared), lifecycle: AgentSessionLifecycle()) {
                .string(try await sut.send(prompt: "inner"))
            }
        }
        
        // Then
        #expect(started.elements == ["inner"])
    }
    
    @Test("an invoke that joins a session with turn handlers of its own calls them after the ones of the invoke that holds it")
    func joiningInvokeCallsItsOwnTurnHandlersAfterTheHoldingOnes() async throws {
        // Given
        let sut = Self.agent(TranscriptBackend(), try temporary.make("turn-joins-own"))
        let called = OrderedCollector<String>()
        let outer = AgentSessionLifecycle(
            onTurnStart: { prompt in called.append("outer start \(prompt)") },
            onTurnEnd: { turn in called.append("outer end \(turn.prompt)") }
        )
        let inner = AgentSessionLifecycle(
            onTurnStart: { prompt in called.append("inner start \(prompt)") },
            onTurnEnd: { turn in called.append("inner end \(turn.prompt)") }
        )
        
        // When
        _ = try await sut.withSession(AgentSessionSettings(), lifecycle: outer) {
            _ = try await sut.withSession(AgentSessionSettings(session: .shared), lifecycle: inner) {
                .string(try await sut.send(prompt: "inner"))
            }
            
            return .string(try await sut.send(prompt: "outer"))
        }
        
        // Then
        #expect(called.elements == [
            "outer start inner", "inner start inner", "outer end inner", "inner end inner",
            "outer start outer", "outer end outer"
        ])
    }
    
    // MARK: - Public
    // MARK: - Private
    private static func agent(
        _ backend: any Backend,
        _ directory: URL,
        contextLimit: Int? = nil
    ) -> AgentService {
        AgentService(
            backend: backend,
            sessions: SessionStore(directory: directory),
            compaction: CompactionSettings(contextLimit: contextLimit)
        )
    }
    
    private static func greetAndBoot(_ agent: AgentService) -> AgentSessionLifecycle {
        AgentSessionLifecycle(
            onSessionStart: { _ = try await agent.send(prompt: "greet") },
            onContextStart: { _ = try await agent.send(prompt: "boot") }
        )
    }
    
    private static func boot(_ agent: AgentService) -> AgentSessionLifecycle {
        AgentSessionLifecycle(onContextStart: { _ = try await agent.send(prompt: "boot") })
    }
}
