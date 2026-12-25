//
//  ToolEventLoop.swift
//  Forge
//
//  Created by JSilver on 12/1/26.
//

import Foundation

/// One agent process of a session, holding a step slot, with the tool handlers
/// of the invoke around it run at each of the process's tool calls. The
/// handlers run in tasks of the task that runs the process, so a step in one
/// is a step of the same run, and beside one another, as the calls come.
struct ToolEventLoop: Sendable {
    // MARK: - Property
    private static let category = "session"
    
    let lifecycle: AgentSessionLifecycle
    let slots: any StepSlotProviding
    /// Handed what the end handlers returned and no agent is known to have
    /// read, once the process is over.
    let onUnread: @Sendable ([AddedContext]) async -> Void
    
    // MARK: - Initializer
    init(
        lifecycle: AgentSessionLifecycle,
        slots: any StepSlotProviding,
        onUnread: @escaping @Sendable ([AddedContext]) async -> Void = { _ in }
    ) {
        self.lifecycle = lifecycle
        self.slots = slots
        self.onUnread = onUnread
    }
    
    // MARK: - Public
    /// A process that runs no step's turn, as a compaction's does not.
    func run(
        _ process: @escaping @Sendable ((any ToolCallObserving)?) async throws -> AgentInvocationResult
    ) async throws -> AgentInvocationResult {
        try await hold(telling: nil) { ledger in try await process(ledger) }
    }
    
    /// The process of a turn. `onEvent` is handed what the process tells of the
    /// turn and what its agent is handed, one event at a time in the order
    /// told, and all of it before this returns or throws.
    func run(
        telling onEvent: @escaping @Sendable (AgentTurnEvent) async -> Void,
        _ process: @escaping @Sendable (
            (any ToolCallObserving)?,
            @escaping AgentInvocation.EventHandler
        ) async throws -> AgentInvocationResult
    ) async throws -> AgentInvocationResult {
        let (events, input) = AsyncStream<AgentTurnEvent>.makeStream()
        
        return try await hold(telling: { event in input.yield(event) }, { ledger in
            // Apart from the turn's own task, whose cancellation would drop
            // what the turn told before it. The backend tells of a denied call
            // as one that failed.
            let relay = Task {
                for await event in events { await onEvent(event.denying(await ledger?.denied ?? [])) }
            }
            let result: Result<AgentInvocationResult, any Error>
            
            do {
                result = .success(try await process(ledger) { event in input.yield(event) })
            } catch {
                result = .failure(error)
            }
            
            input.finish()
            await relay.value
            
            return try result.get()
        })
    }
    
    // MARK: - Private
    private func hold(
        telling tell: (@Sendable (AgentTurnEvent) -> Void)?,
        _ process: @escaping @Sendable (ToolCallLedger?) async throws -> AgentInvocationResult
    ) async throws -> AgentInvocationResult {
        guard lifecycle.hasToolHandler else {
            return try await slots.withStepSlot { try await process(nil) }
        }
        
        try await slots.acquireStepSlot()
        
        let ledger = ToolCallLedger(slots: slots, telling: tell)
        let result: Result<AgentInvocationResult, any Error>
        var isFailed = false
        
        do {
            result = .success(try await drive(process, in: ledger))
        } catch {
            result = .failure(error)
            isFailed = true
        }
        
        let unread = await ledger.unread(isFailed: isFailed)
        
        for addition in unread { await Self.log(addition) }
        
        if !unread.isEmpty { await onUnread(unread.map(\.context)) }
        
        return try result.get()
    }
    
    /// The process, with the handlers of its calls beside it until each ran.
    private func drive(
        _ process: @escaping @Sendable (ToolCallLedger?) async throws -> AgentInvocationResult,
        in ledger: ToolCallLedger
    ) async throws -> AgentInvocationResult {
        // Neither a handler nor the process is cancelled for the other's
        // failure: a call that started has its end handler run to the end.
        let result = await withTaskGroup(of: Result<AgentInvocationResult, any Error>?.self) { group in
            group.addTask {
                let result: Result<AgentInvocationResult, any Error>
                
                do {
                    result = .success(try await process(ledger))
                } catch {
                    result = .failure(error)
                }
                
                await ledger.finish()
                
                return result
            }
            
            for await request in ledger.requests {
                group.addTask {
                    await handle(request, in: ledger)
                    
                    return nil
                }
            }
            
            // A cancelled task stops reading before the backend stops telling.
            await ledger.stopTaking()
            
            var result: Result<AgentInvocationResult, any Error> = .failure(CancellationError())
            
            for await finished in group {
                if let finished { result = finished }
            }
            
            return result
        }
        
        let failure = await ledger.failure
        var late: (any Error)?
        
        // The handlers of what is left run as any other, with no slot held for them.
        for use in await ledger.close() {
            do {
                try await end(use, outcome: Self.outcome(of: use, in: result), in: ledger)
            } catch {
                if failure == nil, late == nil, case .success = result {
                    late = error
                } else {
                    await Self.log(error, of: "tool_end")
                }
            }
        }
        
        if let failure { throw failure }
        
        // The backend's record shows a denied call as one that failed.
        let value = try result.get().denying(await ledger.denied, adding: await ledger.handedOver)
        
        if let late { throw late }
        
        return value
    }
    
    /// Runs the handler a call's event is for and answers the backend. A
    /// handler that fails fails the turn: the backend is answered with the
    /// failure, at this call and at every later one.
    private func handle(_ request: ToolCallLedger.Request, in ledger: ToolCallLedger) async {
        guard await ledger.take(request.id) else { return }
        
        switch request.event {
        case let .start(use):
            let decision: ToolDecision?
            
            do {
                decision = try await start(use)
                
                // A denied call is over where it started.
                if case let .deny(reason) = decision {
                    await ledger.deny(use.id)
                    await conclude(use, outcome: ToolOutcome(status: .denied, output: reason), in: ledger)
                } else {
                    try await ledger.advance(use.id, to: .running)
                }
            } catch {
                if await !ledger.fail(error) { await Self.log(error, of: "tool_start") }
                
                // The call started, so it ends, though its tool never runs.
                await conclude(use, outcome: ToolOutcome(status: .failed, output: Self.message(of: error)), in: ledger)
                
                return await ledger.answer(request.id, with: nil)
            }
            
            await ledger.answer(request.id, with: decision)
        
        case let .end(use, outcome):
            await conclude(use, outcome: outcome, in: ledger)
            await ledger.answer(request.id, with: nil)
        }
    }
    
    /// The call's end handler, and the call off the ledger. Past the turn's
    /// first failure a handler's failure is only logged.
    private func conclude(_ use: ToolUse, outcome: ToolOutcome, in ledger: ToolCallLedger) async {
        do {
            try await end(use, outcome: outcome, in: ledger)
        } catch {
            if await !ledger.fail(error) { await Self.log(error, of: "tool_end") }
        }
        
        try? await ledger.advance(use.id, to: nil)
    }
    
    /// A tool handler runs while the session's turn is still going, so it
    /// runs apart from the session: no `invoke` is around its steps.
    private func start(_ use: ToolUse) async throws -> ToolDecision? {
        guard let onToolStart = lifecycle.onToolStart else { return nil }
        
        return try await AgentSession.apart { try await onToolStart(use) }
    }
    
    private func end(_ use: ToolUse, outcome: ToolOutcome, in ledger: ToolCallLedger) async throws {
        guard let onToolEnd = lifecycle.onToolEnd else { return }
        
        try await AgentSession.apart {
            try await onToolEnd(use, outcome) { context in await ledger.add(context, at: use) }
        }
    }
    
    /// How a call the backend never told the end of ended: what the process's
    /// record of its tools holds of it, or that the process ended first.
    private static func outcome(
        of use: ToolUse,
        in result: Result<AgentInvocationResult, any Error>
    ) -> ToolOutcome {
        guard
            case let .success(result) = result,
            let event = result.toolEvents.first(where: { event in event.id == use.id })
        else {
            return ToolOutcome(status: .failed, output: "the turn ended before the tool did")
        }
        
        return ToolOutcome(event)
    }
    
    private static func log(_ error: any Error, of event: String) async {
        await Log.shared.append(
            "session.handler_failed",
            LogPayload(["event": event, "message": message(of: error)]),
            level: .error,
            category: category
        )
    }
    
    private static func log(_ unread: ToolCallLedger.Addition) async {
        let preview = ValuePreview(.string(unread.context.text))
        
        await Log.shared.append(
            "session.context_unread",
            LogPayload([
                "tool_id": unread.use.id,
                "tool": unread.use.name,
                "text_preview": preview.text,
                "text_len": preview.length
            ]),
            level: .warn,
            category: category
        )
    }
    
    private static func message(of error: any Error) -> String {
        (error as? any ForgeError)?.message ?? String(describing: error)
    }
}
