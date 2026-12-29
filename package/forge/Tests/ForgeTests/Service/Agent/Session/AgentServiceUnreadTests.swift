//
//  AgentServiceUnreadTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/25/26.
//

@testable import Forge
import Foundation
import Testing
import Warp

@Suite("AgentService unread Tests")
struct AgentServiceUnreadTests {
    /// A backend whose turn makes one call, named after the prompt, and leaves
    /// it open: it ends with the process, so no answer carries what its end adds.
    /// The turn that asks for a summary is named `summary`.
    private struct LeavingBackend: Backend {
        // MARK: - Property
        let failingPrompt: String?
        
        // MARK: - Initializer
        // MARK: - Public
        func invoke(_ invocation: AgentInvocation) async throws -> BackendResponse {
            let use = ToolUse(
                id: invocation.isSummaryRequest ? "summary" : invocation.prompt,
                name: "Bash",
                input: .null
            )
            
            _ = try await invocation.toolCalls?.toolWillStart(use)
            
            guard invocation.prompt != failingPrompt else { throw BackendNonzeroExit("exit 1", exitCode: 1) }
            
            return BackendResponse(text: "said \(invocation.prompt)")
        }
        
        // MARK: - Private
    }
    
    // MARK: - Property
    private static let outer = UUID()
    private static let inner = UUID()
    
    // MARK: - Initializer
    // MARK: - Test
    @Test("each turn_end is handed what went unread since the one before it, a failed turn's too")
    func turnEndIsHandedTheUnreadSinceTheLast() async throws {
        // Given
        let sut = AgentService(backend: LeavingBackend(failingPrompt: "two"))
        let turns = OrderedCollector<AgentTurn>()
        let lifecycle = Self.lifecycle(of: Self.outer, into: turns)
        
        // When
        _ = try await sut.withSession(AgentSessionSettings(), lifecycle: lifecycle) {
            _ = try await sut.send(prompt: "one")
            _ = try? await sut.send(prompt: "two")
            
            return .string(try await sut.send(prompt: "three"))
        }
        
        // Then
        #expect(turns.elements.map(\.isFailed) == [false, true, false])
        #expect(
            turns.elements.map { turn in turn.unread.map(\.text) } == [["outer one"], ["outer two"], ["outer three"]]
        )
    }
    
    @Test("what went unread in a turn a handler sent is handed to the turn_end of the body's next turn")
    func unreadOfAHandlersTurnWaitsForTheBodys() async throws {
        // Given
        let sut = AgentService(backend: LeavingBackend(failingPrompt: nil))
        let turns = OrderedCollector<AgentTurn>()
        let lifecycle = Self.lifecycle(of: Self.outer, into: turns) { _ = try await sut.send(prompt: "boot") }
        
        // When
        _ = try await sut.withSession(AgentSessionSettings(), lifecycle: lifecycle) {
            .string(try await sut.send(prompt: "one"))
        }
        
        // Then
        #expect(turns.elements.map { turn in turn.unread.map(\.text) } == [["outer boot", "outer one"]])
    }
    
    @Test("what a compaction's calls returned is handed to the turn_end of the body's next turn")
    func unreadOfACompactionWaitsForTheBodys() async throws {
        // Given
        let sut = AgentService(backend: LeavingBackend(failingPrompt: nil))
        let turns = OrderedCollector<AgentTurn>()
        
        // When
        _ = try await sut.withSession(AgentSessionSettings(), lifecycle: Self.lifecycle(of: Self.outer, into: turns)) {
            _ = try await sut.send(prompt: "one")
            _ = try await sut.compact()
            
            return .string(try await sut.send(prompt: "two"))
        }
        
        // Then
        let unread = turns.elements.map { turn in turn.unread.map(\.text) }
        
        #expect(unread.map(\.count) == [1, 2])
        #expect(unread.last?.first == "outer summary")
    }
    
    @Test("the turn an invoke's turn_end reads holds the unread texts of its own tool_end alone")
    func eachInvokeReadsItsOwnUnread() async throws {
        // Given
        let sut = AgentService(backend: LeavingBackend(failingPrompt: nil))
        let turns = OrderedCollector<AgentTurn>()
        
        // When
        _ = try await sut.withSession(AgentSessionSettings(), lifecycle: Self.lifecycle(of: Self.outer, into: turns)) {
            try await sut.withSession(
                AgentSessionSettings(session: .shared),
                lifecycle: AgentSessionLifecycle(onToolEnd: { use, _, add in
                    await add(AddedContext(invoke: Self.inner, text: "inner \(use.id)"))
                })
            ) {
                .string(try await sut.send(prompt: "one"))
            }
        }
        
        // Then
        let turn = try #require(turns.elements.first)
        
        #expect(turns.elements.count == 1)
        #expect(try Self.unread(of: turn, for: Self.outer) == .array([.string("outer one")]))
        #expect(try Self.unread(of: turn, for: Self.inner) == .array([.string("inner one")]))
    }
    
    // MARK: - Public
    // MARK: - Private
    /// The handlers of an invoke whose `tool_end` returns a text for every call.
    private static func lifecycle(
        of invoke: UUID,
        into turns: OrderedCollector<AgentTurn>,
        onContextStart: AgentSessionLifecycle.Handler? = nil
    ) -> AgentSessionLifecycle {
        AgentSessionLifecycle(
            onContextStart: onContextStart,
            onTurnEnd: { turn in turns.append(turn) },
            onToolEnd: { use, _, add in await add(AddedContext(invoke: invoke, text: "outer \(use.id)")) }
        )
    }
    
    private static func unread(of turn: AgentTurn, for invoke: UUID) throws -> Warp.Value? {
        guard case let .struct(fields) = try turn.value(for: invoke) else { return nil }
        
        return fields["unread"]
    }
}
