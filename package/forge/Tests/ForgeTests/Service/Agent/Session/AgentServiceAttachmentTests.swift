//
//  AgentServiceAttachmentTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/25/26.
//

@testable import Forge
import Foundation
import Testing
import Warp

@Suite("AgentService attachment Tests")
struct AgentServiceAttachmentTests {
    // MARK: - Property
    private static let shot = Forge.Attachment(path: "shot.png", data: AttachmentSample.png)
    private static let summaryCompaction = SummaryCompaction(request: "summarize")
    
    private let temporary = TemporaryDirectory("agent-attachment")
    
    // MARK: - Initializer
    // MARK: - Test
    @Test("a turn's attachments go with its own prompt, and not with the turns its handlers send")
    func attachmentsGoWithTheirTurn() async throws {
        // Given
        let backend = TranscriptBackend()
        let sut = agent(backend, try temporary.make("own"))
        let lifecycle = AgentSessionLifecycle(onContextStart: { _ = try await sut.send(prompt: "boot") })
        
        // When
        _ = try await sut.withSession(AgentSessionSettings(), lifecycle: lifecycle) {
            _ = try await sut.send(prompt: "one", attachments: [Self.shot])
            
            return .string(try await sut.send(prompt: "two"))
        }
        
        // Then
        #expect(backend.invocations.elements.map(\.prompt) == ["boot", "one", "two"])
        #expect(backend.invocations.elements.map(\.attachments) == [[], [Self.shot], []])
    }
    
    @Test("an attachment the backend does not take fails the step before any handler is called, any slot taken or any turn sent")
    func refusalComesBeforeEverythingOfTheTurn() async throws {
        // Given
        let backend = TranscriptBackend()
        let sut = agent(backend, try temporary.make("refused"))
        let slots = SingleStepSlot()
        let called = OrderedCollector<String>()
        let lifecycle = AgentSessionLifecycle(
            onSessionStart: { called.append("session_start") },
            onContextStart: { called.append("context_start") },
            onTurnStart: { _ in called.append("turn_start") },
            onTurnEnd: { _ in called.append("turn_end") }
        )
        
        // When
        await #expect(throws: BackendAttachmentUnsupported.self) {
            _ = try await sut.withSession(AgentSessionSettings(), lifecycle: lifecycle) {
                .string(
                    try await sut.send(
                        prompt: "one",
                        attachments: [Forge.Attachment(path: "notes.txt", data: AttachmentSample.text)],
                        slots: slots
                    )
                )
            }
        }
        
        // Then
        #expect(called.elements.isEmpty)
        #expect(slots.taken == 0)
        #expect(backend.invocations.elements.isEmpty)
    }
    
    @Test("a turn sent again in a new conversation goes with the attachments it had")
    func turnSentAgainKeepsItsAttachments() async throws {
        // Given
        let backend = TranscriptBackend()
        let sut = agent(backend, try temporary.make("lost"))
        let settings = AgentSessionSettings(session: .named(try SessionName("kept")))
        
        _ = try await sut.withSession(settings) { .string(try await sut.send(prompt: "before")) }
        backend.forgetAll()
        
        // When
        let reply = try await sut.withSession(settings) {
            .string(try await sut.send(prompt: "after", attachments: [Self.shot]))
        }
        
        // Then
        let sent = Array(backend.invocations.elements.dropFirst())
        
        guard case let .string(text) = reply else {
            Issue.record("expected string reply")
            return
        }
        
        #expect(text.contains("<summary>"))
        #expect(text.hasSuffix("\n\nafter"))
        #expect(sent.map(\.isSummaryRequest) == [false, true, false])
        #expect(sent.first?.prompt == "after")
        #expect(sent.last?.prompt.hasSuffix("\n\nafter") == true)
        #expect(sent.map(\.attachments) == [[Self.shot], [], [Self.shot]])
    }
    
    @Test("the turn that opens with a summary goes with its attachments, and the turn that asks for it with none")
    func turnAfterACompactionKeepsItsAttachments() async throws {
        // Given
        let backend = TranscriptBackend()
        let sut = agent(backend, try temporary.make("summary"))
        
        // When
        _ = try await sut.withSession(AgentSessionSettings(compactMode: .builtin)) {
            _ = try await sut.send(prompt: "one", attachments: [Self.shot])
            _ = try await sut.compact()
            
            return .string(try await sut.send(prompt: "two", attachments: [Self.shot]))
        }
        
        // Then
        let invocations = backend.invocations.elements
        
        #expect(invocations.map(\.isSummaryRequest) == [false, true, false])
        #expect(invocations.last?.prompt == Self.summaryCompaction.opening("two", after: "one,summarize"))
        #expect(invocations.map(\.attachments) == [[Self.shot], [], [Self.shot]])
    }
    
    // MARK: - Public
    // MARK: - Private
    private func agent(_ backend: any Backend, _ directory: URL) -> AgentService {
        AgentService(
            backend: backend,
            sessions: SessionStore(directory: directory),
            compaction: CompactionSettings(summary: Self.summaryCompaction)
        )
    }
}
