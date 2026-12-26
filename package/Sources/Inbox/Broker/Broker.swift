//
//  Broker.swift
//  Inbox
//
//  Created by JSilver on 12/25/26.
//

import Foundation

/// Stands between those who ask and those who answer. A call is named by its
/// caller, and is settled by the one reply that names it, at once or when what
/// it waits for comes.
public struct Broker: Sendable {
    // MARK: - Property
    public private(set) var ledger: Ledger
    
    /// The call that waits for the answer of each open question.
    private var askers: [Question.ID: String] = [:]
    /// The calls that wait for the ledger to change.
    private var watchers: [String] = []
    
    private let makeID: @Sendable () -> String
    
    // MARK: - Initializer
    /// No call outlives the broker it was made to, so what the ledger still
    /// holds open is closed as unanswered.
    public init(
        resuming ledger: Ledger,
        at now: Date,
        makeID: @escaping @Sendable () -> String = {
            String(UUID().uuidString.prefix(8)).lowercased()
        }
    ) {
        self.ledger = ledger
        self.makeID = makeID
        
        self.ledger.withdrawAll(at: now)
    }
    
    // MARK: - Public
    public mutating func take(
        _ request: Request,
        as call: String,
        from sender: Sender,
        at now: Date
    ) -> [Reply] {
        let revision = ledger.revision
        let replies: [Reply]
        
        do throws(Refusal) {
            replies = try settle(request, as: call, from: sender, at: now)
        } catch {
            replies = [Reply(to: [call], .refusal(error))]
        }
        
        return replies + wakeWatchers(since: revision)
    }
    
    /// The caller stopped waiting: a question it asked is closed as unanswered.
    public mutating func cancel(_ call: String, at now: Date) -> [Reply] {
        let revision = ledger.revision
        
        watchers.removeAll { watcher in watcher == call }
        
        if let id = askers.first(where: { _, asker in asker == call })?.key {
            askers.removeValue(forKey: id)
            ledger.withdraw(id, at: now)
        }
        
        return wakeWatchers(since: revision)
    }
    
    // MARK: - Private
    private mutating func settle(
        _ request: Request,
        as call: String,
        from sender: Sender,
        at now: Date
    ) throws(Refusal) -> [Reply] {
        switch request {
        case let .ask(parameters):
            let question = Question(
                id: unusedID(),
                group: parameters.group,
                title: parameters.title,
                body: parameters.body,
                choices: parameters.choices,
                subject: parameters.subject,
                from: sender,
                askedAt: now
            )
            
            if let answer = ledger.ask(question) {
                return [Reply(to: [call], .answer(answer, remembered: true))]
            }
            
            askers[question.id] = call
            
            return []
        
        case .list:
            return [Reply(to: [call], .ledger(ledger))]
        
        case let .wait(parameters):
            guard parameters.revision == ledger.revision else {
                return [Reply(to: [call], .ledger(ledger))]
            }
            
            watchers.append(call)
            
            return []
        
        case let .answer(parameters):
            try ledger.answer(
                parameters.id,
                with: parameters.answer,
                remember: parameters.remember,
                from: sender,
                at: now
            )
            
            let done = Reply(to: [call], .done)
            
            guard let asker = askers.removeValue(forKey: parameters.id) else { return [done] }
            
            return [Reply(to: [asker], .answer(parameters.answer, remembered: false)), done]
        
        case let .forget(parameters):
            try ledger.forget(group: parameters.group, subject: parameters.subject, from: sender)
            
            return [Reply(to: [call], .done)]
        }
    }
    
    private mutating func wakeWatchers(since revision: Int) -> [Reply] {
        guard ledger.revision != revision, !watchers.isEmpty else { return [] }
        
        defer { watchers.removeAll() }
        
        return [Reply(to: watchers, .ledger(ledger))]
    }
    
    private func unusedID() -> String {
        var id = makeID()
        
        while ledger.contains(id) { id = makeID() }
        
        return id
    }
}
