//
//  ToolEventLoopTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/1/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("ToolEventLoop Tests")
struct ToolEventLoopTests {
    struct HandlerFailed: Error, Equatable {}
    
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Lifecycle
    // MARK: - Test
    @Test("a process of an invoke without a tool handler runs with no observer, under one slot")
    func processWithoutToolHandlerHasNoObserver() async throws {
        // Given
        let slots = SingleStepSlot()
        let sut = ToolEventLoop(lifecycle: AgentSessionLifecycle(), slots: slots)
        
        // When
        let result = try await sut.run { toolCalls in
            AgentInvocationResult(text: toolCalls == nil ? "none" : "some", durationMs: 0)
        }
        
        // Then
        #expect(result.text == "none")
        #expect(slots.taken == 1)
    }
    
    @Test("what the start handler returns is the backend's answer, and the call ends as the backend tells")
    func startDecisionReachesTheBackend() async throws {
        // Given
        let events = OrderedCollector<String>()
        let sut = ToolEventLoop(
            lifecycle: AgentSessionLifecycle(
                onToolStart: { use in
                    events.append("start \(use.id)")
                    
                    return .allow
                },
                onToolEnd: { use, outcome in events.append("end \(use.id) \(outcome.status) \(outcome.output)") }
            ),
            slots: FreeStepSlot()
        )
        
        // When
        let result = try await sut.run { toolCalls in
            let decision = try await toolCalls?.toolWillStart(Self.use("a"))
            
            try await toolCalls?.toolDidEnd(Self.use("a"), outcome: ToolOutcome(output: "done"))
            
            return AgentInvocationResult(text: decision == .allow ? "allowed" : "other", durationMs: 0)
        }
        
        // Then
        #expect(result.text == "allowed")
        #expect(events.elements == ["start a", "end a succeeded done"])
    }
    
    @Test("a call the start handler denies ends at once, failed and denied, with the reason")
    func deniedCallEndsAtOnce() async throws {
        // Given
        let outcomes = OrderedCollector<ToolOutcome>()
        let sut = ToolEventLoop(
            lifecycle: AgentSessionLifecycle(
                onToolStart: { _ in .deny(reason: "not here") },
                onToolEnd: { _, outcome in outcomes.append(outcome) }
            ),
            slots: FreeStepSlot()
        )
        
        // When
        let result = try await sut.run { toolCalls in
            let decision = try await toolCalls?.toolWillStart(Self.use("a"))
            
            return AgentInvocationResult(
                text: decision == .deny(reason: "not here") ? "denied" : "other",
                toolEvents: [ToolEvent(id: "a", name: "Bash", result: "not here", isError: true)],
                durationMs: 0
            )
        }
        
        // Then
        #expect(result.text == "denied")
        #expect(result.toolEvents.map(\.isDenied) == [true])
        #expect(outcomes.elements == [ToolOutcome(status: .denied, output: "not here")])
    }
    
    @Test("the process lets go of its slot while a handler runs and holds one again as the tool runs")
    func slotIsFreeWhileAHandlerRuns() async throws {
        // Given
        let slots = SingleStepSlot()
        let sut = ToolEventLoop(
            lifecycle: AgentSessionLifecycle(
                onToolStart: { _ in
                    // Fails where the process still holds the one slot.
                    try await slots.withStepSlot {}
                    
                    return nil
                },
                onToolEnd: { _, _ in try await slots.withStepSlot {} }
            ),
            slots: slots
        )
        
        // When
        _ = try await sut.run { toolCalls in
            _ = try await toolCalls?.toolWillStart(Self.use("a"))
            
            // The tool runs, so the slot is the process's again.
            await #expect(throws: SingleStepSlot.Taken.self) { try await slots.acquireStepSlot() }
            
            try await toolCalls?.toolDidEnd(Self.use("a"), outcome: ToolOutcome(output: ""))
            
            return AgentInvocationResult(text: "", durationMs: 0)
        }
        
        // Then
        try await slots.withStepSlot {}
    }
    
    @Test("a handler's step runs on the one slot while the tool of another call runs")
    func handlerTakesTheOneSlotBesideARunningTool() async throws {
        // Given
        let slots = SingleStepSlot()
        let sut = ToolEventLoop(
            lifecycle: AgentSessionLifecycle(
                onToolStart: { use in
                    // Fails where the process still holds the one slot.
                    if use.id == "b" { try await slots.withStepSlot {} }
                    
                    return nil
                },
                onToolEnd: { use, _ in
                    if use.id == "b" { try await slots.withStepSlot {} }
                }
            ),
            slots: slots
        )
        
        // When
        let result = try await sut.run { toolCalls in
            _ = try await toolCalls?.toolWillStart(Self.use("a"))
            _ = try await toolCalls?.toolWillStart(Self.use("b"))
            
            try await toolCalls?.toolDidEnd(Self.use("b"), outcome: ToolOutcome(output: ""))
            
            return AgentInvocationResult(text: "through", durationMs: 0)
        }
        
        // Then
        #expect(result.text == "through")
    }
    
    @Test("the process holds no slot until the last call that waits for a handler is answered")
    func slotIsTakenAgainForTheLastAnswer() async throws {
        // Given
        let slots = SingleStepSlot()
        let (arrivals, arrived) = AsyncStream<Void>.makeStream()
        let (releases, release) = AsyncStream<Void>.makeStream()
        let sut = ToolEventLoop(
            lifecycle: AgentSessionLifecycle(
                onToolStart: { use in
                    guard use.id == "b" else { return nil }
                    
                    arrived.finish()
                    
                    for await _ in releases {}
                    
                    return nil
                }
            ),
            slots: slots
        )
        
        // When
        let result = try await sut.run { toolCalls in
            async let last = toolCalls?.toolWillStart(Self.use("b"))
            
            for await _ in arrivals {}
            
            _ = try await toolCalls?.toolWillStart(Self.use("a"))
            
            let isFreeBefore = (try? await slots.withStepSlot {}) != nil
            
            release.finish()
            
            _ = try await last
            
            let isFreeAfter = (try? await slots.withStepSlot {}) != nil
            
            return AgentInvocationResult(text: "\(isFreeBefore) \(isFreeAfter)", durationMs: 0)
        }
        
        // Then
        #expect(result.text == "true false")
    }
    
    @Test("a call the backend's record shows over ends then, and once")
    func recordedEndEndsACallNoOneToldTheEndOf() async throws {
        // Given
        let ended = OrderedCollector<String>()
        let sut = ToolEventLoop(
            lifecycle: AgentSessionLifecycle(
                onToolEnd: { use, outcome in ended.append("\(use.id) \(outcome.status) \(outcome.output)") }
            ),
            slots: FreeStepSlot()
        )
        
        // When
        _ = try await sut.run { toolCalls in
            _ = try await toolCalls?.toolWillStart(Self.use("a"))
            
            try await toolCalls?.toolDidEnd(id: "a", outcome: ToolOutcome(status: .failed, output: "refused"))
            // Neither a call that is over nor one never started ends again.
            try await toolCalls?.toolDidEnd(id: "a", outcome: ToolOutcome(output: "again"))
            try await toolCalls?.toolDidEnd(Self.use("a"), outcome: ToolOutcome(output: "again"))
            try await toolCalls?.toolDidEnd(id: "unheard", outcome: ToolOutcome(output: ""))
            
            _ = try await toolCalls?.toolWillStart(Self.use("b"))
            
            return AgentInvocationResult(text: "", durationMs: 0)
        }
        
        // Then
        #expect(ended.elements == ["a failed refused", "b failed the turn ended before the tool did"])
    }
    
    @Test("the handlers of calls made together run beside one another")
    func handlersOfParallelCallsRunTogether() async throws {
        // Given
        let (arrivals, arrived) = AsyncStream<String>.makeStream()
        let (releases, release) = AsyncStream<Void>.makeStream()
        let sut = ToolEventLoop(
            lifecycle: AgentSessionLifecycle(
                onToolStart: { use in
                    arrived.yield(use.id)
                    
                    // Neither returns before both arrived.
                    for await _ in releases { break }
                    
                    return nil
                }
            ),
            slots: FreeStepSlot()
        )
        
        // When
        let result = try await sut.run { toolCalls in
            async let first = toolCalls?.toolWillStart(Self.use("a"))
            async let second = toolCalls?.toolWillStart(Self.use("b"))
            
            var seen: Set<String> = []
            
            for await id in arrivals {
                seen.insert(id)
                
                if seen.count == 2 { break }
            }
            
            release.finish()
            
            _ = try await (first, second)
            
            return AgentInvocationResult(text: seen.sorted().joined(), durationMs: 0)
        }
        
        // Then
        #expect(result.text == "ab")
    }
    
    @Test("a start handler that fails fails the turn, and its call ends failed with the message")
    func failingStartHandlerFailsTheTurn() async throws {
        // Given
        let outcomes = OrderedCollector<ToolOutcome>()
        let sut = ToolEventLoop(
            lifecycle: AgentSessionLifecycle(
                onToolStart: { _ in throw HandlerFailed() },
                onToolEnd: { _, outcome in outcomes.append(outcome) }
            ),
            slots: FreeStepSlot()
        )
        let answers = OrderedCollector<Bool>()
        
        // When
        await #expect(throws: HandlerFailed.self) {
            try await sut.run { toolCalls in
                // The backend is told of the failure and ends its turn on its own.
                do {
                    _ = try await toolCalls?.toolWillStart(Self.use("a"))
                } catch {
                    answers.append(error is HandlerFailed)
                }
                
                do {
                    _ = try await toolCalls?.toolWillStart(Self.use("b"))
                } catch {
                    answers.append(error is HandlerFailed)
                }
                
                return AgentInvocationResult(text: "", durationMs: 0)
            }
        }
        
        // Then
        #expect(answers.elements == [true, true])
        #expect(outcomes.elements.map(\.status) == [.failed])
    }
    
    @Test(
        "where the start handlers of calls made together both fail, the first is the turn's and the other is logged",
        .exclusive(.logSink)
    )
    func laterFailureOfAStartHandlerIsLogged() async throws {
        // Given
        let (arrivals, arrived) = AsyncStream<Void>.makeStream()
        let (releases, release) = AsyncStream<Void>.makeStream()
        let sut = ToolEventLoop(
            lifecycle: AgentSessionLifecycle(
                onToolStart: { use in
                    arrived.yield()
                    
                    // Neither fails before both arrived.
                    for await _ in releases { break }
                    
                    throw BackendProtocolViolation("start-failure-\(use.id)")
                }
            ),
            slots: FreeStepSlot()
        )
        
        // When
        let (failure, logged) = try await LogSinkCapture.capture("tool-start-failures") { capture in
            let failure = await #expect(throws: BackendProtocolViolation.self) {
                try await sut.run { toolCalls in
                    async let first = toolCalls?.toolWillStart(Self.use("a"))
                    async let second = toolCalls?.toolWillStart(Self.use("b"))
                    
                    var count = 0
                    
                    for await _ in arrivals {
                        count += 1
                        
                        if count == 2 { break }
                    }
                    
                    release.finish()
                    
                    _ = try? await first
                    _ = try? await second
                    
                    return AgentInvocationResult(text: "", durationMs: 0)
                }
            }
            
            return (failure, capture.records(kind: "session.handler_failed"))
        }
        
        // Then
        let messages = Set(["start-failure-a", "start-failure-b"])
        let mine = logged.filter { record in messages.contains(record.payload["message"]?.stringValue ?? "") }
        
        #expect(mine.map { record in record.payload["event"]?.stringValue } == ["tool_start"])
        #expect(Set(mine.compactMap { record in record.payload["message"]?.stringValue }) == messages.subtracting([failure?.message ?? ""]))
    }
    
    @Test("an end handler that fails fails the turn")
    func failingEndHandlerFailsTheTurn() async throws {
        // Given
        let sut = ToolEventLoop(
            lifecycle: AgentSessionLifecycle(onToolEnd: { _, _ in throw HandlerFailed() }),
            slots: FreeStepSlot()
        )
        
        // When, Then
        await #expect(throws: HandlerFailed.self) {
            try await sut.run { toolCalls in
                _ = try await toolCalls?.toolWillStart(Self.use("a"))
                
                try? await toolCalls?.toolDidEnd(Self.use("a"), outcome: ToolOutcome(output: ""))
                
                return AgentInvocationResult(text: "", durationMs: 0)
            }
        }
    }
    
    @Test("a call the backend never told the end of ends as the turn does, with what the turn records of it")
    func callWithoutAnEndIsEndedWithTheTurn() async throws {
        // Given
        let outcomes = OrderedCollector<String>()
        let sut = ToolEventLoop(
            lifecycle: AgentSessionLifecycle(
                onToolEnd: { use, outcome in outcomes.append("\(use.id) \(outcome.status) \(outcome.output)") }
            ),
            slots: FreeStepSlot()
        )
        
        // When
        _ = try await sut.run { toolCalls in
            _ = try await toolCalls?.toolWillStart(Self.use("a"))
            _ = try await toolCalls?.toolWillStart(Self.use("b"))
            
            return AgentInvocationResult(
                text: "",
                toolEvents: [ToolEvent(id: "a", name: "Bash", input: nil, result: "refused", isError: true)],
                durationMs: 0
            )
        }
        
        // Then
        #expect(outcomes.elements == ["a failed refused", "b failed the turn ended before the tool did"])
    }
    
    @Test("the calls of a process that fails still end, and the process's failure is the turn's")
    func callsOfAFailedProcessStillEnd() async throws {
        // Given
        let ended = OrderedCollector<String>()
        let sut = ToolEventLoop(
            lifecycle: AgentSessionLifecycle(onToolEnd: { use, _ in ended.append(use.id) }),
            slots: FreeStepSlot()
        )
        
        // When
        await #expect(throws: BackendProtocolViolation.self) {
            try await sut.run { toolCalls in
                _ = try await toolCalls?.toolWillStart(Self.use("a"))
                
                throw BackendProtocolViolation("gone")
            }
        }
        
        // Then
        #expect(ended.elements == ["a"])
    }
    
    @Test("the calls open as the turn is cancelled still end")
    func callsOfACancelledTurnStillEnd() async throws {
        // Given
        let ended = OrderedCollector<String>()
        let (starts, started) = AsyncStream<Void>.makeStream()
        let sut = ToolEventLoop(
            lifecycle: AgentSessionLifecycle(onToolEnd: { use, _ in ended.append(use.id) }),
            slots: FreeStepSlot()
        )
        let turn = Task {
            try await sut.run { toolCalls in
                _ = try await toolCalls?.toolWillStart(Self.use("a"))
                
                started.finish()
                
                try await Task.sleep(for: .seconds(60))
                
                return AgentInvocationResult(text: "", durationMs: 0)
            }
        }
        
        for await _ in starts {}
        
        // When
        turn.cancel()
        
        // Then
        await #expect(throws: CancellationError.self) { try await turn.value }
        #expect(ended.elements == ["a"])
    }
    
    @Test("a call the start handler denied is told as denied, whatever the backend tells of its end")
    func deniedCallIsToldAsDenied() async throws {
        // Given
        let events = OrderedCollector<AgentTurnEvent>()
        let sut = ToolEventLoop(
            lifecycle: AgentSessionLifecycle(
                onToolStart: { use in use.id == "a" ? .deny(reason: "not here") : nil }
            ),
            slots: FreeStepSlot()
        )
        
        // When
        _ = try await sut.run(
            telling: { event in events.append(event) },
            { toolCalls, onEvent in
                for id in ["a", "b"] {
                    onEvent(.toolStarted(Self.use(id)))
                    _ = try await toolCalls?.toolWillStart(Self.use(id))
                    onEvent(.toolEnded(Self.use(id), ToolOutcome(status: .failed, output: "no \(id)")))
                }
                
                return AgentInvocationResult(text: "", durationMs: 0)
            }
        )
        
        // Then
        #expect(
            events.elements == [
                .toolStarted(Self.use("a")),
                .toolEnded(Self.use("a"), ToolOutcome(status: .denied, output: "no a")),
                .toolStarted(Self.use("b")),
                .toolEnded(Self.use("b"), ToolOutcome(status: .failed, output: "no b"))
            ]
        )
    }
    
    @Test("a turn that is cancelled hands on all it told before it throws", arguments: [true, false])
    func cancelledTurnHandsOnWhatItTold(hasToolHandler: Bool) async throws {
        // Given
        let events = OrderedCollector<AgentTurnEvent>()
        let sut = ToolEventLoop(
            lifecycle: hasToolHandler ? AgentSessionLifecycle(onToolEnd: { _, _ in }) : AgentSessionLifecycle(),
            slots: FreeStepSlot()
        )
        
        // When
        let turn = Task {
            try await sut.run(
                telling: { event in
                    try? await Task.sleep(for: .milliseconds(10))
                    events.append(event)
                },
                { _, onEvent in
                    onEvent(.message("one"))
                    
                    while !Task.isCancelled { await Task.yield() }
                    
                    // Long enough for the cancellation to reach whoever it would.
                    await Task.detached { try? await Task.sleep(for: .milliseconds(50)) }.value
                    
                    onEvent(.message("two"))
                    
                    throw CancellationError()
                }
            )
        }
        
        while events.elements.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        
        turn.cancel()
        
        // Then
        await #expect(throws: CancellationError.self) { try await turn.value }
        #expect(events.elements == [.message("one"), .message("two")])
    }
    
    // MARK: - Public
    // MARK: - Private
    private static func use(_ id: String) -> ToolUse {
        ToolUse(id: id, name: "Bash", input: .object([:]))
    }
}
