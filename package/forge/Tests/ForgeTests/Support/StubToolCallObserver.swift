//
//  StubToolCallObserver.swift
//  ForgeTests
//
//  Created by JSilver on 12/1/26.
//

@testable import Forge
import Foundation

/// Answers every call's start with `decision`, or fails with `failure` at the
/// start, or leaves that out, and at the end, denies the calls `denying` names,
/// adds to the answer that ends a call what `adding` has for it, once, and
/// keeps what it was told.
final class StubToolCallObserver: ToolCallObserving, @unchecked Sendable {
    // MARK: - Property
    private let decision: ToolDecision?
    private let failure: (any Error)?
    private let failsAtStart: Bool
    private let denying: [String: String]
    private let lock = NSLock()
    private var adding: [String: String]
    private var startedCalls: [ToolUse] = []
    private var endedCalls: [(use: ToolUse, outcome: ToolOutcome)] = []
    private var limits: [Int?] = []
    private var isOver = false
    
    var started: [ToolUse] { lock.withLock { startedCalls } }
    var ended: [(use: ToolUse, outcome: ToolOutcome)] { lock.withLock { endedCalls } }
    var contextLimits: [Int?] { lock.withLock { limits } }
    var isProcessOver: Bool { lock.withLock { isOver } }
    
    // MARK: - Initializer
    init(
        decision: ToolDecision? = nil,
        failure: (any Error)? = nil,
        failsAtStart: Bool = true,
        denying: [String: String] = [:],
        adding: [String: String] = [:]
    ) {
        self.decision = decision
        self.failure = failure
        self.failsAtStart = failsAtStart
        self.denying = denying
        self.adding = adding
    }
    
    // MARK: - Lifecycle
    func toolWillStart(_ use: ToolUse) async throws -> ToolDecision? {
        lock.withLock { startedCalls.append(use) }
        
        if let failure, failsAtStart { throw failure }
        
        return denying[use.id].map { reason in .deny(reason: reason) } ?? decision
    }
    
    func toolDidEnd(_ use: ToolUse, outcome: ToolOutcome) async throws {
        lock.withLock { endedCalls.append((use: use, outcome: outcome)) }
        
        if let failure { throw failure }
    }
    
    func toolDidEnd(id: String, outcome: ToolOutcome) async throws {
        let use = ToolUse(id: id, name: "", input: .null)
        
        lock.withLock { endedCalls.append((use: use, outcome: outcome)) }
        
        if let failure { throw failure }
    }
    
    func takeContext(endedBy use: ToolUse, limit: Int?) async -> String? {
        lock.withLock {
            limits.append(limit)
            
            return adding.removeValue(forKey: use.id)
        }
    }
    
    func processDidEnd() async {
        lock.withLock { isOver = true }
    }
    
    // MARK: - Public
    // MARK: - Private
}
