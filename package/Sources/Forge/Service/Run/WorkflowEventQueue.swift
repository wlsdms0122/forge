//
//  WorkflowEventQueue.swift
//  Forge
//
//  Created by JSilver on 12/28/26.
//

import Foundation

/// The events that wait for a reader who may be slower than they come. What
/// waits is limited by the memory it takes: one event is a line of a tool, and
/// another the whole output of a command.
final class WorkflowEventQueue: @unchecked Sendable {
    struct Entry: Sendable {
        // MARK: - Property
        let event: WorkflowEvent
        let placement: RunSubtree.Placement
        
        // MARK: - Initializer
        // MARK: - Public
        // MARK: - Private
    }
    
    // MARK: - Property
    /// An event of a turn takes one or two kilobytes, so a reader that pauses
    /// is tens of thousands of them away from this. An output of megabytes is
    /// told at once by its step and by each run that returns it, and a reader
    /// that keeps up has room for all of those.
    static let defaultLimit = 64 * 1_024 * 1_024
    
    private let limit: Int
    private let entries: AsyncStream<Entry>
    private let input: AsyncStream<Entry>.Continuation
    private let lock = NSLock()
    private var footprint = 0
    private var overflowed = false
    
    /// Whether the reader fell so far behind that it was given up.
    var isOverflowed: Bool { lock.withLock { overflowed } }
    
    // MARK: - Initializer
    init(limit: Int) {
        let (entries, input) = AsyncStream<Entry>.makeStream()
        
        self.limit = limit
        self.entries = entries
        self.input = input
    }
    
    // MARK: - Public
    /// Adds an entry, or answers false where as much as the limit waits already.
    /// An entry larger than the limit still goes to a reader that keeps up.
    func append(_ entry: Entry) -> Bool {
        let fits = lock.withLock {
            guard footprint < limit else {
                overflowed = true
                
                return false
            }
            
            footprint += entry.event.footprint
            
            return true
        }
        
        if fits { input.yield(entry) } else { input.finish() }
        
        return fits
    }
    
    /// The next entry, nil once the queue is finished and read, or given up.
    func next() async -> Entry? {
        var iterator = entries.makeAsyncIterator()
        
        guard let entry = await iterator.next() else { return nil }
        
        return lock.withLock {
            footprint -= entry.event.footprint
            
            return overflowed ? nil : entry
        }
    }
    
    func finish() {
        input.finish()
    }
    
    // MARK: - Private
}
