//
//  WorkflowEventBus.swift
//  Forge
//
//  Created by JSilver on 8/9/26.
//

import Foundation

actor WorkflowEventBus {
    typealias Token = UUID
    
    private struct Follower {
        // MARK: - Property
        var subtree: RunSubtree
        let queue: WorkflowEventQueue
        let onOverflow: @Sendable () -> Void
        
        // MARK: - Initializer
        // MARK: - Public
        // MARK: - Private
    }
    
    // MARK: - Property
    private var subscribers: [Token: AsyncStream<WorkflowEvent>.Continuation] = [:]
    private var followers: [Token: Follower] = [:]
    
    var subscriberCount: Int { subscribers.count + followers.count }
    
    // MARK: - Initializer
    init() {
    }
    
    // MARK: - Public
    /// Every event of every run, however many wait.
    func subscribe() -> (Token, AsyncStream<WorkflowEvent>) {
        let token = UUID()
        let stream = AsyncStream<WorkflowEvent> { continuation in
            self.subscribers[token] = continuation
        }
        
        return (token, stream)
    }
    
    /// The events of a run and those below it, up to `limit` bytes of them
    /// waiting. A follower that lets more wait is told no more: its queue ends
    /// and `onOverflow` is called, and no publisher waits for it.
    func follow(
        _ subtree: RunSubtree,
        limit: Int,
        onOverflow: @escaping @Sendable () -> Void
    ) -> (Token, WorkflowEventQueue) {
        let token = UUID()
        let queue = WorkflowEventQueue(limit: limit)
        
        followers[token] = Follower(subtree: subtree, queue: queue, onOverflow: onOverflow)
        
        return (token, queue)
    }
    
    func unsubscribe(_ token: Token) {
        followers.removeValue(forKey: token)?.queue.finish()
        
        if let continuation = subscribers.removeValue(forKey: token) {
            continuation.finish()
        }
    }
    
    func publish(_ event: WorkflowEvent) {
        for (_, continuation) in subscribers {
            continuation.yield(event)
        }
        
        for token in Array(followers.keys) {
            guard let placement = followers[token]?.subtree.place(event) else { continue }
            guard followers[token]?.queue.append(.init(event: event, placement: placement)) == false else { continue }
            
            followers.removeValue(forKey: token)?.onOverflow()
        }
    }
    
    // MARK: - Private
}
