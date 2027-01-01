//
//  AgentServiceReloadTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/25/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("AgentService Reload Tests")
struct AgentServiceReloadTests {
    // MARK: - Property
    private static let report = ConfigReport(tomlPath: nil, entries: [])
    
    private let temporary = TemporaryDirectory("liveagent-reload")
    
    // MARK: - Initializer
    // MARK: - Test
    @Test("an invoke that has opened its session sends its next turn to the backend it opened with")
    func openInvokeKeepsItsBackend() async throws {
        // Given
        let before = TranscriptBackend()
        let after = TranscriptBackend()
        let snapshot = ConfigSnapshot(Self.report, invoke: Self.configuration(before))
        let sut = try makeAgent(snapshot)
        
        // When
        let open = try await sut.withSession(AgentSessionSettings()) {
            _ = try await sut.send(prompt: "one")
            _ = await snapshot.replace(with: Self.report, invoke: Self.configuration(after))
            
            return .string(try await sut.send(prompt: "two"))
        }
        let next = try await sut.withSession(AgentSessionSettings()) {
            .string(try await sut.send(prompt: "three"))
        }
        
        // Then
        #expect(open == .string("one,two"))
        #expect(next == .string("three"))
        #expect(before.invocations.elements.map(\.prompt) == ["one", "two"])
        #expect(after.invocations.elements.map(\.prompt) == ["three"])
    }
    
    @Test("an invoke that has opened its session is compacted at the size and with the prompt it opened with")
    func openInvokeKeepsItsCompaction() async throws {
        // Given
        let backend = PlainTranscriptBackend()
        let summary = SummaryCompaction(request: "summarize")
        let snapshot = ConfigSnapshot(
            Self.report,
            invoke: Self.configuration(backend, CompactionSettings(contextLimit: 500, summary: summary))
        )
        let sut = try makeAgent(snapshot)
        let settings = AgentSessionSettings(session: .named(try SessionName("kept")))
        
        _ = try await sut.withSession(settings) { .string(try await sut.send(prompt: "one")) }
        
        // When
        let reply = try await sut.withSession(settings) {
            _ = await snapshot.replace(
                with: Self.report,
                invoke: Self.configuration(
                    backend,
                    CompactionSettings(summary: SummaryCompaction(request: "summarize anew"))
                )
            )
            
            return .string(try await sut.send(prompt: "two"))
        }
        
        // Then
        #expect(reply == .string(summary.opening("two", after: "one,summarize")))
    }
    
    @Test("an invoke that waited for its name opens with the configuration in force once the wait is over")
    func waitingInvokeOpensWithWhatIsInForce() async throws {
        // Given
        let before = TranscriptBackend()
        let after = TranscriptBackend()
        let snapshot = ConfigSnapshot(Self.report, invoke: Self.configuration(before))
        let store = SessionStore(directory: try temporary.make("waiting"))
        let sut = AgentService(executor: AgentExecutor(), sessions: store, configuration: { await snapshot.invoke })
        let name = try SessionName("shared")
        let settings = AgentSessionSettings(session: .named(name))
        let (entered, enteredSignal) = AsyncStream<Void>.makeStream()
        let (leave, leaveSignal) = AsyncStream<Void>.makeStream()
        
        let holder = Task {
            try await sut.withSession(settings) {
                _ = try await sut.send(prompt: "opened")
                
                enteredSignal.yield()
                for await _ in leave { break }
                
                return .string(try await sut.send(prompt: "held"))
            }
        }
        
        for await _ in entered { break }
        
        let waiting = Task {
            try await sut.withSession(settings) { .string(try await sut.send(prompt: "waited")) }
        }
        
        while try await store.entry(name).waiting < 1 { await Task.yield() }
        
        // When
        _ = await snapshot.replace(with: Self.report, invoke: Self.configuration(after))
        
        leaveSignal.yield()
        
        _ = try await holder.value
        _ = try await waiting.value
        
        // Then
        #expect(before.invocations.elements.map(\.prompt) == ["opened", "held"])
        #expect(after.invocations.elements.last?.prompt.hasSuffix("waited") == true)
    }
    
    // MARK: - Public
    // MARK: - Private
    private static func configuration(
        _ backend: any Backend,
        _ compaction: CompactionSettings = CompactionSettings()
    ) -> InvokeConfiguration {
        InvokeConfiguration(backends: BackendRegistry(["claude": backend]), compaction: compaction)
    }
    
    private func makeAgent(_ snapshot: ConfigSnapshot) throws -> AgentService {
        AgentService(
            executor: AgentExecutor(),
            sessions: SessionStore(directory: try temporary.make("sessions")),
            configuration: { await snapshot.invoke }
        )
    }
}
