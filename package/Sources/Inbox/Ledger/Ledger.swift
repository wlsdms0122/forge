//
//  Ledger.swift
//  Inbox
//
//  Created by JSilver on 12/25/26.
//

import Foundation

/// Every question held, every one lately closed and every answer remembered.
/// `revision` moves with each change, and with nothing else.
public struct Ledger: Codable, Equatable, Sendable {
    // MARK: - Property
    private static let closedLimit = 200
    
    public private(set) var revision = 0
    public private(set) var open: [Question] = []
    /// The latest is last.
    public private(set) var closed: [ClosedQuestion] = []
    public private(set) var remembered: [RememberedAnswer] = []
    
    // MARK: - Initializer
    public init() {}
    
    // MARK: - Public
    func contains(_ id: Question.ID) -> Bool {
        open.contains { question in question.id == id }
            || closed.contains { entry in entry.question.id == id }
    }
    
    /// Opens the question, or closes it at once and returns the answer where
    /// one that fits it is remembered.
    mutating func ask(_ question: Question) -> Answer? {
        revision += 1
        
        guard
            let known = remembered.first(where: { entry in entry.covers(question) }),
            (try? question.check(known.answer)) != nil
        else {
            open.append(question)
            
            return nil
        }
        
        close(
            question,
            as: .answered(known.answer, from: known.answeredFrom, remembered: true),
            at: question.askedAt
        )
        
        return known.answer
    }
    
    mutating func answer(
        _ id: Question.ID,
        with answer: Answer,
        remember: Bool,
        from sender: Sender,
        at now: Date
    ) throws(Refusal) {
        guard let index = open.firstIndex(where: { question in question.id == id }) else {
            throw contains(id) ? .alreadyClosed(id: id) : .unknownQuestion(id: id)
        }
        
        let question = open[index]
        
        try sender.requireOtherRoot(than: question.from)
        try question.check(answer)
        
        if remember {
            guard let entry = RememberedAnswer(
                question: question,
                answer: answer,
                answeredFrom: sender,
                answeredAt: now
            )
            else {
                throw .notRememberable(id: id)
            }
            
            remembered.removeAll { entry in entry.covers(question) }
            remembered.append(entry)
        }
        
        open.remove(at: index)
        close(question, as: .answered(answer, from: sender, remembered: false), at: now)
        revision += 1
    }
    
    /// Closes a question no one waits for any more. One already closed stays as it is.
    mutating func withdraw(_ id: Question.ID, at now: Date) {
        guard let index = open.firstIndex(where: { question in question.id == id }) else { return }
        
        close(open.remove(at: index), as: .unanswered, at: now)
        revision += 1
    }
    
    mutating func withdrawAll(at now: Date) {
        guard !open.isEmpty else { return }
        
        for question in open { close(question, as: .unanswered, at: now) }
        
        open.removeAll()
        revision += 1
    }
    
    /// Without a subject the whole group is forgotten.
    mutating func forget(
        group: String,
        subject: String?,
        from sender: Sender
    ) throws(Refusal) {
        let forgotten = remembered.filter { entry in entry.isUnder(group: group, subject: subject) }
        
        guard !forgotten.isEmpty else {
            throw .nothingRemembered(group: group, subject: subject)
        }
        
        for entry in forgotten { try sender.requireOtherRoot(than: entry.from) }
        
        remembered.removeAll { entry in entry.isUnder(group: group, subject: subject) }
        revision += 1
    }
    
    // MARK: - Private
    private mutating func close(_ question: Question, as outcome: Outcome, at now: Date) {
        closed.append(ClosedQuestion(question: question, outcome: outcome, closedAt: now))
        closed.removeFirst(max(0, closed.count - Self.closedLimit))
    }
}
