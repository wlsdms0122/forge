//
//  AgentSessionLifecycleTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/2/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("AgentSessionLifecycle Tests")
struct AgentSessionLifecycleTests {
    struct HandlerFailed: Error, Equatable {}
    struct JoiningHandlerFailed: Error, Equatable {}
    
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Lifecycle
    // MARK: - Test
    @Test(
        "a joined tool_start asks the holding invoke first, a denial of either stands, and the joining one decides past that",
        arguments: [
            (ToolDecision.deny(reason: "outer"), ToolDecision.allow, ToolDecision.deny(reason: "outer"), ["outer"]),
            (ToolDecision.allow, ToolDecision.deny(reason: "inner"), ToolDecision.deny(reason: "inner"), ["outer", "inner"]),
            (ToolDecision.allow, nil, ToolDecision.allow, ["outer", "inner"]),
            (nil, ToolDecision.allow, ToolDecision.allow, ["outer", "inner"]),
            (nil, nil, nil, ["outer", "inner"])
        ] as [(ToolDecision?, ToolDecision?, ToolDecision?, [String])]
    )
    func joinedToolStartDecision(
        outer: ToolDecision?,
        inner: ToolDecision?,
        expected: ToolDecision?,
        asked: [String]
    ) async throws {
        // Given
        let called = OrderedCollector<String>()
        let sut = AgentSessionLifecycle(onToolStart: { _ in
            called.append("inner")
            return inner
        }).joining(AgentSessionLifecycle(onToolStart: { _ in
            called.append("outer")
            return outer
        }), onDroppedFailure: { _, _ in })
        
        // When
        let decision = try await sut.onToolStart?(ToolUse(id: "call", name: "Bash", input: .null))
        
        // Then
        #expect(decision == expected)
        #expect(called.elements == asked)
    }
    
    @Test("a joined tool_end calls the holding invoke's handler, then the joining one's")
    func joinedToolEndCallsBoth() async throws {
        // Given
        let called = OrderedCollector<String>()
        let sut = AgentSessionLifecycle(onToolEnd: { _, _, _ in called.append("inner") })
            .joining(
                AgentSessionLifecycle(onToolEnd: { _, _, _ in called.append("outer") }),
                onDroppedFailure: { _, _ in }
            )
        
        // When
        try await sut.onToolEnd?(
            ToolUse(id: "call", name: "Bash", input: .null),
            ToolOutcome(status: .succeeded, output: "")
        ) { _ in }
        
        // Then
        #expect(called.elements == ["outer", "inner"])
    }
    
    @Test(
        "a joined tool_end has the texts of both, the holding invoke's first, one's kept where the other fails",
        arguments: [
            (nil, ["outer", "inner"]),
            ("outer", ["inner"]),
            ("inner", ["outer"])
        ] as [(String?, [String])]
    )
    func joinedToolEndHasTheTextsOfBoth(failing: String?, expected: [String]) async throws {
        // Given
        let added = OrderedCollector<String>()
        let handler = { (name: String) -> AgentSessionLifecycle in
            AgentSessionLifecycle(onToolEnd: { _, _, add in
                guard name != failing else { throw HandlerFailed() }
                
                await add(AddedContext(invoke: UUID(), text: name))
            })
        }
        let sut = handler("inner").joining(handler("outer"), onDroppedFailure: { _, _ in })
        
        // When
        do {
            try await sut.onToolEnd?(
                ToolUse(id: "call", name: "Bash", input: .null),
                ToolOutcome(output: "")
            ) { context in added.append(context.text) }
        } catch is HandlerFailed {
            #expect(failing != nil)
        }
        
        // Then
        #expect(added.elements == expected)
    }
    
    @Test("a joined end handler runs past the failure of the holding invoke's, and that failure is thrown")
    func joinedEndHandlerRunsPastAFailure() async throws {
        // Given
        let called = OrderedCollector<String>()
        let sut = AgentSessionLifecycle(
            onTurnEnd: { _ in called.append("inner turn") },
            onToolEnd: { _, _, _ in called.append("inner tool") }
        ).joining(AgentSessionLifecycle(
            onTurnEnd: { _ in throw HandlerFailed() },
            onToolEnd: { _, _, _ in throw HandlerFailed() }
        ), onDroppedFailure: { _, _ in })
        
        // When
        await #expect(throws: HandlerFailed.self) {
            try await sut.onTurnEnd?(AgentTurn(prompt: "one", isFailed: false, text: ""))
        }
        await #expect(throws: HandlerFailed.self) {
            try await sut.onToolEnd?(
                ToolUse(id: "call", name: "Bash", input: .null),
                ToolOutcome(status: .succeeded, output: "")
            ) { _ in }
        }
        
        // Then
        #expect(called.elements == ["inner turn", "inner tool"])
    }
    
    @Test("where both end handlers fail the holding invoke's failure is thrown, and the joining one's is handed over as dropped")
    func joinedEndHandlersBothFail() async throws {
        // Given
        let dropped = OrderedCollector<String>()
        let sut = AgentSessionLifecycle(
            onTurnEnd: { _ in throw JoiningHandlerFailed() },
            onToolEnd: { _, _, _ in throw JoiningHandlerFailed() }
        ).joining(
            AgentSessionLifecycle(
                onTurnEnd: { _ in throw HandlerFailed() },
                onToolEnd: { _, _, _ in throw HandlerFailed() }
            ),
            onDroppedFailure: { event, error in dropped.append("\(event): \(error is JoiningHandlerFailed)") }
        )
        
        // When
        await #expect(throws: HandlerFailed.self) {
            try await sut.onTurnEnd?(AgentTurn(prompt: "one", isFailed: false, text: ""))
        }
        await #expect(throws: HandlerFailed.self) {
            try await sut.onToolEnd?(
                ToolUse(id: "call", name: "Bash", input: .null),
                ToolOutcome(status: .succeeded, output: "")
            ) { _ in }
        }
        
        // Then
        #expect(dropped.elements == ["turn_end: true", "tool_end: true"])
    }
    
    @Test("a joined start handler does not run past the failure of the holding invoke's")
    func joinedStartHandlerStopsAtAFailure() async throws {
        // Given
        let called = OrderedCollector<String>()
        let sut = AgentSessionLifecycle(
            onContextStart: { called.append("inner context") },
            onTurnStart: { _ in called.append("inner turn") }
        ).joining(AgentSessionLifecycle(
            onContextStart: { throw HandlerFailed() },
            onTurnStart: { _ in throw HandlerFailed() }
        ), onDroppedFailure: { _, _ in })
        
        // When
        await #expect(throws: HandlerFailed.self) { try await sut.onContextStart?() }
        await #expect(throws: HandlerFailed.self) { try await sut.onTurnStart?("one") }
        
        // Then
        #expect(called.elements.isEmpty)
    }
    
    @Test("an invoke that joins with no handler for an event uses the holding invoke's")
    func joinedLifecycleKeepsTheHoldingHandler() async throws {
        // Given
        let called = OrderedCollector<String>()
        let sut = AgentSessionLifecycle()
            .joining(AgentSessionLifecycle(onContextStart: { called.append("outer") }), onDroppedFailure: { _, _ in })
        
        // When
        try await sut.onContextStart?()
        
        // Then
        #expect(called.elements == ["outer"])
        #expect(sut.onSessionStart == nil)
    }
    
    // MARK: - Public
    // MARK: - Private
}
