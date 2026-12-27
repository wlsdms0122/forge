//
//  Ledger.swift
//  Inbox
//
//  Created by JSilver on 12/25/26.
//

import Foundation

/// Every question held, every answer that waits, every question lately closed
/// and every answer remembered.
/// `revision` moves with each change, and with nothing else.
public struct Ledger: Codable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case revision
        case open
        case answered
        case closed
        case remembered
    }
    
    // MARK: - Property
    private static let closedLimit = 200
    
    public private(set) var revision = 0
    public private(set) var open: [Question] = []
    /// In the order they were answered.
    public private(set) var answered: [AnsweredQuestion] = []
    /// The latest is last.
    public private(set) var closed: [ClosedQuestion] = []
    public private(set) var remembered: [RememberedAnswer] = []
    
    // MARK: - Initializer
    public init() {}
    
    /// A ledger of 0.14.0 has no `answered`.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        
        self.revision = try container.decode(Int.self, forKey: .revision)
        self.open = try container.decode([Question].self, forKey: .open)
        self.answered = try container.decodeIfPresent([AnsweredQuestion].self, forKey: .answered) ?? []
        self.closed = try container.decode([ClosedQuestion].self, forKey: .closed)
        self.remembered = try container.decode([RememberedAnswer].self, forKey: .remembered)
    }
    
    // MARK: - Public
    func contains(_ id: Question.ID) -> Bool {
        open.contains { question in question.id == id }
            || answered.contains { entry in entry.question.id == id }
            || closed.contains { entry in entry.question.id == id }
    }
    
    /// Opens the question, or settles it at once and returns the answer where
    /// one that fits it is remembered.
    @discardableResult
    mutating func ask(_ question: Question) -> Answer? {
        revision += 1
        
        guard
            let known = remembered.first(where: { entry in entry.covers(question) }),
            (try? question.check(known.answer)) != nil
        else {
            open.append(question)
            
            return nil
        }
        
        settle(question, with: known.answer, from: known.answeredFrom, remembered: true, at: question.askedAt)
        
        return known.answer
    }
    
    mutating func answer(
        _ id: Question.ID,
        with answer: Answer,
        remember: Bool,
        from sender: Sender,
        at now: Date
    ) throws(Refusal) {
        try sender.requireOutsideRuns()
        
        guard let index = open.firstIndex(where: { question in question.id == id }) else {
            throw contains(id) ? .alreadyClosed(id: id) : .unknownQuestion(id: id)
        }
        
        let question = open[index]
        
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
        revision += 1
        settle(question, with: answer, from: sender, remembered: false, at: now)
    }
    
    /// Closes a question no one waits for any more. One already closed stays as it is.
    mutating func withdraw(_ id: Question.ID, at now: Date) {
        guard let index = open.firstIndex(where: { question in question.id == id }) else { return }
        
        close(open.remove(at: index), as: .unanswered, at: now)
        revision += 1
    }
    
    mutating func withdrawAsked(at now: Date) {
        let asked = open.filter { question in !question.isLeft }
        
        guard !asked.isEmpty else { return }
        
        for question in asked { close(question, as: .unanswered, at: now) }
        
        open.removeAll { question in !question.isLeft }
        revision += 1
    }
    
    /// Closes a question that was left and needs no answer any more.
    mutating func withdrawLeft(_ id: Question.ID, at now: Date) throws(Refusal) {
        guard let question = open.first(where: { question in question.id == id }) else {
            throw contains(id) ? .alreadyClosed(id: id) : .unknownQuestion(id: id)
        }
        
        guard question.isLeft else { throw .asked(id: id) }
        
        withdraw(id, at: now)
    }
    
    /// Closes the questions, whose answers were given to the sender.
    mutating func take(_ entries: [AnsweredQuestion], from sender: Sender, at now: Date) {
        guard !entries.isEmpty else { return }
        
        let taken = Set(entries.map(\.question.id))
        
        answered.removeAll { entry in taken.contains(entry.question.id) }
        
        for entry in entries {
            close(
                entry.question,
                as: .answered(entry.answer, from: entry.answeredFrom, remembered: entry.remembered),
                at: now,
                taking: Taking(answeredAt: entry.answeredAt, takenFrom: sender)
            )
        }
        
        revision += 1
    }
    
    /// Has answers that were taken wait again, each in its place among those
    /// that wait by now.
    mutating func putBack(_ entries: [AnsweredQuestion]) {
        let returned = Set(entries.map(\.question.id))
        
        closed.removeAll { entry in returned.contains(entry.question.id) }
        answered = (entries + answered).sorted { $0.revision < $1.revision }
        revision += 1
    }
    
    /// Without a subject the whole group is forgotten.
    mutating func forget(
        group: String,
        subject: String?,
        from sender: Sender
    ) throws(Refusal) {
        try sender.requireOutsideRuns()
        
        guard remembered.contains(where: { entry in entry.isUnder(group: group, subject: subject) }) else {
            throw .nothingRemembered(group: group, subject: subject)
        }
        
        remembered.removeAll { entry in entry.isUnder(group: group, subject: subject) }
        revision += 1
    }
    
    // MARK: - Private
    private mutating func settle(
        _ question: Question,
        with answer: Answer,
        from sender: Sender,
        remembered: Bool,
        at now: Date
    ) {
        guard question.isLeft else {
            close(question, as: .answered(answer, from: sender, remembered: remembered), at: now)
            
            return
        }
        
        answered.append(
            AnsweredQuestion(
                question: question,
                answer: answer,
                answeredFrom: sender,
                answeredAt: now,
                remembered: remembered,
                revision: revision
            )
        )
    }
    
    private mutating func close(
        _ question: Question,
        as outcome: Outcome,
        at now: Date,
        taking: Taking? = nil
    ) {
        closed.append(ClosedQuestion(question: question, outcome: outcome, closedAt: now, taking: taking))
        closed.removeFirst(max(0, closed.count - Self.closedLimit))
    }
}
