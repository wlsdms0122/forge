//
//  ToolCallLedger.swift
//  Forge
//
//  Created by JSilver on 12/1/26.
//

import Foundation

/// The tool calls of one agent process that are open, started and not over
/// yet, and the process's hold on its step slot. The backend tells it of each
/// call, and it hands the call to whoever runs the handlers and waits for
/// their answer. While every open call waits for a handler nothing of the
/// process runs, so it lets go of the slot until one is answered.
actor ToolCallLedger: ToolCallObserving {
    enum Phase: Sendable {
        /// The call waits for its start handler.
        case starting
        /// The backend runs the tool.
        case running
        /// The call waits for its end handler.
        case ending
    }
    
    enum Event: Sendable {
        case start(ToolUse)
        case end(ToolUse, ToolOutcome)
    }
    
    /// A call's event, waiting for the answer `answer` takes under `id`.
    struct Request: Sendable {
        // MARK: - Property
        let id: Int
        let event: Event
        
        // MARK: - Initializer
        // MARK: - Public
        // MARK: - Private
    }
    
    // MARK: - Property
    // The events in the order the backend told of them, over once the ledger is closed.
    nonisolated let requests: AsyncStream<Request>
    
    // What failed the turn: the first handler that failed.
    private(set) var failure: (any Error)?
    
    private let slots: any StepSlotProviding
    private let input: AsyncStream<Request>.Continuation
    private var open: [(use: ToolUse, phase: Phase)] = []
    private var replies: [Int: CheckedContinuation<ToolDecision?, any Error>] = [:]
    private var nextRequest = 0
    // The requests whose handler someone took up.
    private var taken: Set<Int> = []
    // The calls that are over, by the backend's name.
    private var ended: Set<String> = []
    // The calls a start handler denied.
    private(set) var denied: Set<String> = []
    private var isTaking = true
    private var isClosed = false
    private var isHoldingSlot = true
    private var isSettling = false
    private var settlements: [CheckedContinuation<Void, any Error>] = []
    
    // A call that runs a subagent is the subagent at work, whose own calls
    // are open beside it: it holds the slot for them no more than the
    // agent's own thinking does.
    private var wantsSlot: Bool {
        guard !isClosed else { return false }
        
        let calls = open.filter { call in !(call.phase == .running && call.use.runsSubagent) }
        
        return calls.isEmpty || calls.contains { call in call.phase == .running }
    }
    
    // MARK: - Initializer
    /// The process already holds a slot of `slots`.
    init(slots: any StepSlotProviding) {
        let (requests, input) = AsyncStream<Request>.makeStream()
        
        self.slots = slots
        self.requests = requests
        self.input = input
    }
    
    // MARK: - Lifecycle
    func toolWillStart(_ use: ToolUse) async throws -> ToolDecision? {
        // A turn a handler failed starts no more tools.
        if let failure { throw failure }
        
        open.append((use: use, phase: .starting))
        
        try await settle()
        
        return try await request(.start(use))
    }
    
    func toolDidEnd(_ use: ToolUse, outcome: ToolOutcome) async throws {
        // A call ends once, whoever tells of it again.
        guard !ended.contains(use.id) else { return }
        
        if let index = open.firstIndex(where: { call in call.use.id == use.id }) {
            open[index].phase = .ending
        } else {
            open.append((use: use, phase: .ending))
        }
        
        try await settle()
        
        _ = try await request(.end(use, outcome))
    }
    
    func toolDidEnd(id: String, outcome: ToolOutcome) async throws {
        // A call that waits for a handler is told of by the handler's end.
        guard let call = open.first(where: { call in call.use.id == id }), call.phase == .running else { return }
        
        try await toolDidEnd(call.use, outcome: outcome)
    }
    
    // MARK: - Public
    /// The call moved on: the tool runs, or, with no phase, the call is over.
    func advance(_ id: String, to phase: Phase?) async throws {
        guard let index = open.firstIndex(where: { call in call.use.id == id }) else { return }
        
        if let phase {
            open[index].phase = phase
        } else {
            open.remove(at: index)
            ended.insert(id)
        }
        
        try await settle()
    }
    
    func deny(_ id: String) {
        denied.insert(id)
    }
    
    /// Whether the request still waits for the handler the caller is about to run.
    func take(_ request: Int) -> Bool {
        guard replies[request] != nil else { return false }
        
        taken.insert(request)
        
        return true
    }
    
    /// The handler is done. A turn a handler failed is answered with that failure.
    func answer(_ request: Int, with decision: ToolDecision?) {
        replies.removeValue(forKey: request)?.resume(
            with: failure.map { failure in .failure(failure) } ?? .success(decision)
        )
    }
    
    /// Whether this is the failure the turn fails with, the first.
    func fail(_ error: any Error) -> Bool {
        guard failure == nil else { return false }
        
        failure = error
        
        return true
    }
    
    /// The backend told of every call it will.
    func finish() {
        input.finish()
    }
    
    /// No one reads the events any more, so a request no one took has no
    /// answer coming, and neither has a later one.
    func stopTaking() {
        isTaking = false
        input.finish()
        
        for request in replies.keys where !taken.contains(request) {
            replies.removeValue(forKey: request)?.resume(throwing: CancellationError())
        }
    }
    
    /// The process is over and holds no slot. The calls that started and that
    /// no end handler ran for are handed back.
    func close() async -> [ToolUse] {
        let left = open.filter { call in call.phase != .starting }.map(\.use)
        
        isClosed = true
        open = []
        
        try? await settle()
        
        return left
    }
    
    // MARK: - Private
    private func request(_ event: Event) async throws -> ToolDecision? {
        try await withCheckedThrowingContinuation { reply in
            let id = nextRequest
            
            nextRequest += 1
            
            guard isTaking, case .enqueued = input.yield(Request(id: id, event: event)) else {
                reply.resume(throwing: CancellationError())
                
                return
            }
            
            replies[id] = reply
        }
    }
    
    /// Takes the slot or lets go of it until the hold is what the open calls
    /// want. The calls move on while this waits for the pool, so it looks
    /// again before it stops, and whoever comes meanwhile waits for it.
    private func settle() async throws {
        guard !isSettling else {
            return try await withCheckedThrowingContinuation { settlement in settlements.append(settlement) }
        }
        
        isSettling = true
        
        var result: Result<Void, any Error> = .success(())
        
        do {
            while isHoldingSlot != wantsSlot {
                if wantsSlot {
                    try await slots.acquireStepSlot()
                    
                    isHoldingSlot = true
                } else {
                    isHoldingSlot = false
                    
                    await slots.releaseStepSlot()
                }
            }
        } catch {
            result = .failure(error)
        }
        
        isSettling = false
        
        let waiting = settlements
        
        settlements = []
        
        for settlement in waiting { settlement.resume(with: result) }
        
        try result.get()
    }
}
