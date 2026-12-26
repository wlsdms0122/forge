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
/// their answer. While a call waits for a handler the process holds no slot,
/// so a step of the handler can take it. It holds what the end handlers
/// returned for the agent until an answer to the backend carries it.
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
    
    /// A text for the agent, and the call it was returned at.
    struct Addition: Sendable {
        // MARK: - Property
        let use: ToolUse
        let context: AddedContext
        var isHandedOver = false
        
        // MARK: - Initializer
        // MARK: - Public
        // MARK: - Private
    }
    
    // MARK: - Property
    // The most one answer adds, in UTF-16 units. claude puts a longer text in
    // a file its agent may not read, and shows the start of it.
    private static let additionLimit = 10_000
    private static let additionSeparator = "\n\n"
    
    // What the agent was handed of what was returned at each call, by the backend's name for it.
    var handedOver: [String: String] {
        Dictionary(
            additions
                .filter(\.isHandedOver)
                .map { addition in (addition.use.id, addition.context.text) },
            uniquingKeysWith: { first, second in first + Self.additionSeparator + second }
        )
    }
    
    // The events in the order the backend told of them, over once the ledger is closed.
    nonisolated let requests: AsyncStream<Request>
    
    // What failed the turn: the first handler that failed.
    private(set) var failure: (any Error)?
    
    private let slots: any StepSlotProviding
    // Takes the events of the turn the process runs; nil where it runs none.
    // What the agent of a compaction reads is no part of the conversation it leaves.
    private let tell: (@Sendable (AgentTurnEvent) -> Void)?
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
    private var additions: [Addition] = []
    // An answer to a process that is over is read by no one.
    private var isProcessOver = false
    private var isTaking = true
    private var isClosed = false
    private var isHoldingSlot = true
    private var isSettling = false
    private var settlements: [CheckedContinuation<Void, any Error>] = []
    
    private var wantsSlot: Bool { !isClosed && open.allSatisfy { call in call.phase == .running } }
    
    // MARK: - Initializer
    /// The process already holds a slot of `slots`.
    init(slots: any StepSlotProviding, telling tell: (@Sendable (AgentTurnEvent) -> Void)?) {
        let (requests, input) = AsyncStream<Request>.makeStream()
        
        self.slots = slots
        self.tell = tell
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
    
    /// The answer to a subagent's call is read by that subagent, so it carries
    /// what was returned at the call alone. One to the turn's own agent carries
    /// what still waits from its earlier calls too, as much as fits.
    func takeContext(endedBy use: ToolUse) -> String? {
        guard !isProcessOver, let tell else { return nil }
        
        var taken: [String] = []
        var room = Self.additionLimit
        
        for index in additions.indices where !additions[index].isHandedOver {
            let addition = additions[index]
            let isForReader = use.isSubagents ? addition.use.id == use.id : !addition.use.isSubagents
            let length = addition.context.text.utf16.count
            
            guard isForReader, length <= Self.additionLimit else { continue }
            guard length <= room else { break }
            
            additions[index].isHandedOver = true
            room -= length + Self.additionSeparator.utf16.count
            taken.append(addition.context.text)
            tell(.contextAdded(addition.use, addition.context.text))
        }
        
        return taken.isEmpty ? nil : taken.joined(separator: Self.additionSeparator)
    }
    
    func processDidEnd() {
        isProcessOver = true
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
    
    func add(_ context: AddedContext, at use: ToolUse) {
        additions.append(Addition(use: use, context: context))
    }
    
    /// What no agent is known to have read as the process is over: what no
    /// answer carried, and all of it where the turn failed, whose agent may
    /// have stopped before the request that would have read it.
    func unread(isFailed: Bool) -> [Addition] {
        additions.filter { addition in isFailed || !addition.isHandedOver }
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
    
    /// The backend told of every call it will, and its process is over.
    func finish() {
        processDidEnd()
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
