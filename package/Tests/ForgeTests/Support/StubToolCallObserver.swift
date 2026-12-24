//
//  StubToolCallObserver.swift
//  ForgeTests
//
//  Created by JSilver on 12/1/26.
//

@testable import Forge
import Foundation

/// Answers every call's start with `decision`, or fails with `failure` at the
/// start and the end, and keeps what it was told.
final class StubToolCallObserver: ToolCallObserving, @unchecked Sendable {
    // MARK: - Property
    private let decision: ToolDecision?
    private let failure: (any Error)?
    private let lock = NSLock()
    private var startedCalls: [ToolUse] = []
    private var endedCalls: [(use: ToolUse, outcome: ToolOutcome)] = []
    
    var started: [ToolUse] { lock.withLock { startedCalls } }
    var ended: [(use: ToolUse, outcome: ToolOutcome)] { lock.withLock { endedCalls } }
    
    // MARK: - Initializer
    init(decision: ToolDecision? = nil, failure: (any Error)? = nil) {
        self.decision = decision
        self.failure = failure
    }
    
    // MARK: - Lifecycle
    func toolWillStart(_ use: ToolUse) async throws -> ToolDecision? {
        lock.withLock { startedCalls.append(use) }
        
        if let failure { throw failure }
        
        return decision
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
    
    // MARK: - Public
    // MARK: - Private
}
