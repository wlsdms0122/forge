//
//  AnsweredQuestion.swift
//  Inbox
//
//  Created by JSilver on 12/27/26.
//

import Foundation

/// A question that was left and whose answer no one has taken. Written as the
/// question's own fields with those of its answer beside them.
public struct AnsweredQuestion: Codable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case answer
        case answeredFrom = "answered_from"
        case answeredAt = "answered_at"
        case remembered
        case revision
    }
    
    // MARK: - Property
    public let question: Question
    public let answer: Answer
    public let answeredFrom: Sender
    public let answeredAt: Date
    public let remembered: Bool
    /// The one the ledger came to with the answer.
    public let revision: Int
    
    // MARK: - Initializer
    init(
        question: Question,
        answer: Answer,
        answeredFrom: Sender,
        answeredAt: Date,
        remembered: Bool,
        revision: Int
    ) {
        self.question = question
        self.answer = answer
        self.answeredFrom = answeredFrom
        self.answeredAt = answeredAt
        self.remembered = remembered
        self.revision = revision
    }
    
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        
        self.question = try Question(from: decoder)
        self.answer = try container.decode(Answer.self, forKey: .answer)
        self.answeredFrom = try container.decode(Sender.self, forKey: .answeredFrom)
        self.answeredAt = try container.decode(Date.self, forKey: .answeredAt)
        self.remembered = try container.decode(Bool.self, forKey: .remembered)
        self.revision = try container.decode(Int.self, forKey: .revision)
    }
    
    // MARK: - Public
    public func encode(to encoder: any Encoder) throws {
        try question.encode(to: encoder)
        
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(answer, forKey: .answer)
        try container.encode(answeredFrom, forKey: .answeredFrom)
        try container.encode(answeredAt, forKey: .answeredAt)
        try container.encode(remembered, forKey: .remembered)
        try container.encode(revision, forKey: .revision)
    }
    
    // MARK: - Private
}
