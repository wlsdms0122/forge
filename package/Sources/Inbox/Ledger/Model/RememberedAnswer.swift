//
//  RememberedAnswer.swift
//  Inbox
//
//  Created by JSilver on 12/25/26.
//

import Foundation

/// An answer that stands for every later question of its group and subject.
public struct RememberedAnswer: Codable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case group
        case subject
        case title
        case from
        case answer
        case answeredFrom = "answered_from"
        case answeredAt = "answered_at"
    }
    
    // MARK: - Property
    public let group: String
    public let subject: String
    /// The title of the question it was given to.
    public let title: String
    /// Who asked that question.
    public let from: Sender
    public let answer: Answer
    public let answeredFrom: Sender
    public let answeredAt: Date
    
    // MARK: - Initializer
    /// Nil where the question has no group or no subject.
    init?(question: Question, answer: Answer, answeredFrom: Sender, answeredAt: Date) {
        guard let group = question.group, let subject = question.subject else { return nil }
        
        self.group = group
        self.subject = subject
        self.title = question.title
        self.from = question.from
        self.answer = answer
        self.answeredFrom = answeredFrom
        self.answeredAt = answeredAt
    }
    
    // MARK: - Public
    func covers(_ question: Question) -> Bool {
        question.group == group && question.subject == subject
    }
    
    /// Without a subject, whether it is in the group.
    func isUnder(group: String, subject: String?) -> Bool {
        self.group == group && (subject == nil || self.subject == subject)
    }
    
    // MARK: - Private
}
