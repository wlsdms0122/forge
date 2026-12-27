//
//  Broker.swift
//  Inbox
//
//  Created by JSilver on 12/25/26.
//

import Foundation
import Handover

/// Stands between those who ask, those who answer and those who take. A call is
/// named by its caller, and is settled by the one reply that names it, at once or
/// when what it waits for comes.
public struct Broker: Sendable {
    // MARK: - Property
    public private(set) var ledger: Ledger
    
    /// The call that waits for the answer of each open question.
    private var askers: [Question.ID: String] = [:]
    /// The calls that wait for the ledger to change.
    private var watchers: [String] = []
    private var handouts = HandoutHistory<AnsweredQuestion>()
    
    private let size: @Sendable (AnsweredQuestion) -> Int
    private let makeID: @Sendable () -> String
    
    // MARK: - Initializer
    /// No call outlives the broker it was made to, so what the ledger still
    /// holds open of what was asked is closed as unanswered. `size` is how many
    /// UTF-16 units an answer is as its reader gets it.
    public init(
        resuming ledger: Ledger,
        at now: Date,
        size: @escaping @Sendable (AnsweredQuestion) -> Int,
        makeID: @escaping @Sendable () -> String = {
            String(UUID().uuidString.prefix(8)).lowercased()
        }
    ) {
        self.ledger = ledger
        self.size = size
        self.makeID = makeID
        
        self.ledger.withdrawAsked(at: now)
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
    
    /// The caller left before its answer: a question it asked is closed as
    /// unanswered, and the answers it was given wait again.
    public mutating func cancel(_ call: String, at now: Date) -> [Reply] {
        let revision = ledger.revision
        
        watchers.removeAll { watcher in watcher == call }
        
        if let id = askers.first(where: { _, asker in asker == call })?.key {
            askers.removeValue(forKey: id)
            ledger.withdraw(id, at: now)
        }
        
        if let handout = handouts.takeBack(from: call) { ledger.putBack(handout.items) }
        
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
                askedAt: now,
                isLeft: false
            )
            
            if let answer = ledger.ask(question) {
                return [Reply(to: [call], .answer(answer, remembered: true))]
            }
            
            askers[question.id] = call
            
            return []
        
        case let .leave(parameters):
            let question = Question(
                id: unusedID(),
                group: parameters.group,
                title: parameters.title,
                body: parameters.body,
                choices: parameters.choices,
                subject: parameters.subject,
                from: sender,
                askedAt: now,
                isLeft: true
            )
            
            ledger.ask(question)
            
            return [Reply(to: [call], .left(question.id))]
        
        case let .take(parameters):
            let waiting = ledger.answered.filter { entry in entry.question.group == parameters.group }
            let answers = handouts.give(waiting, under: parameters.group, to: call, size: size)
            
            ledger.take(answers, from: sender, at: now)
            
            return [Reply(to: [call], .answers(answers, remaining: waiting.count - answers.count))]
        
        case let .withdraw(parameters):
            try ledger.withdrawLeft(parameters.id, at: now)
            
            return [Reply(to: [call], .done)]
        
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
