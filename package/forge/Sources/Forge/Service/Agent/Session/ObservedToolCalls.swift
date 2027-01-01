//
//  ObservedToolCalls.swift
//  Forge
//
//  Created by JSilver on 12/31/26.
//

import Foundation

/// The tool calls observed on a turn's event stream, in the order they started.
/// Used to populate `Forge.Turn.tools` when a turn fails before returning a
/// result.
final class ObservedToolCalls: @unchecked Sendable {
    private struct Entry {
        var use: ToolUse
        var outcome: ToolOutcome?
        var addedContext: String?
    }
    
    // MARK: - Property
    private static let textLimit = 300
    private static let contextSeparator = "\n\n"
    
    private let lock = NSLock()
    private var entries: [Entry] = []
    private var indexByID: [String: Int] = [:]
    
    // MARK: - Initializer
    init() {}
    
    // MARK: - Public
    func record(_ event: AgentTurnEvent) {
        lock.withLock {
            switch event {
            case .message:
                return
            
            case let .toolStarted(use):
                if let index = indexByID[use.id] {
                    entries[index].use = use
                } else {
                    indexByID[use.id] = entries.count
                    entries.append(Entry(use: use))
                }
            
            case let .toolEnded(use, outcome):
                let trimmed = ToolOutcome(
                    status: outcome.status,
                    output: String(outcome.output.prefix(Self.textLimit))
                )
                
                if let index = indexByID[use.id] {
                    entries[index].outcome = trimmed
                } else {
                    indexByID[use.id] = entries.count
                    entries.append(Entry(use: use, outcome: trimmed))
                }
            
            case let .contextAdded(use, text):
                guard let index = indexByID[use.id] else { return }
                
                let combined = entries[index].addedContext.map { existing in
                    existing + Self.contextSeparator + text
                } ?? text
                
                entries[index].addedContext = String(combined.prefix(Self.textLimit))
            }
        }
    }
    
    func reset() {
        lock.withLock {
            entries = []
            indexByID = [:]
        }
    }
    
    /// Each observed call, settling any that never ended to a failed outcome.
    func settled() -> [ToolCall] {
        lock.withLock {
            entries.map { entry in
                ToolCall(
                    use: entry.use,
                    outcome: entry.outcome ?? ToolOutcome(status: .failed, output: ToolOutcome.unended),
                    addedContext: entry.addedContext
                )
            }
        }
    }
    
    // MARK: - Private
}
