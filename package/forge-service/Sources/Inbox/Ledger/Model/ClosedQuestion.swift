//
//  ClosedQuestion.swift
//  Inbox
//
//  Created by JSilver on 12/25/26.
//

import Foundation

/// Written as the question's own fields with those of its end beside them.
public struct ClosedQuestion: Codable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case outcome
        case answer
        case answeredFrom = "answered_from"
        case remembered
        case closedAt = "closed_at"
    }
    
    private enum OutcomeName: String, Codable {
        case answered
        case unanswered
    }
    
    // MARK: - Property
    public let question: Question
    public let outcome: Outcome
    public let closedAt: Date
    /// Nil where the question was asked, or closed without an answer.
    public let taking: Taking?
    
    // MARK: - Initializer
    init(question: Question, outcome: Outcome, closedAt: Date, taking: Taking? = nil) {
        self.question = question
        self.outcome = outcome
        self.closedAt = closedAt
        self.taking = taking
    }
    
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        
        self.question = try Question(from: decoder)
        self.closedAt = try container.decode(Date.self, forKey: .closedAt)
        
        switch try container.decode(OutcomeName.self, forKey: .outcome) {
        case .answered:
            self.taking = question.isLeft ? try Taking(from: decoder) : nil
            self.outcome = .answered(
                try container.decode(Answer.self, forKey: .answer),
                from: try container.decode(Sender.self, forKey: .answeredFrom),
                remembered: try container.decode(Bool.self, forKey: .remembered)
            )
        
        case .unanswered:
            self.taking = nil
            self.outcome = .unanswered
        }
    }
    
    // MARK: - Public
    public func encode(to encoder: any Encoder) throws {
        try question.encode(to: encoder)
        try taking?.encode(to: encoder)
        
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(closedAt, forKey: .closedAt)
        
        switch outcome {
        case let .answered(answer, sender, remembered):
            try container.encode(OutcomeName.answered, forKey: .outcome)
            try container.encode(answer, forKey: .answer)
            try container.encode(sender, forKey: .answeredFrom)
            try container.encode(remembered, forKey: .remembered)
        
        case .unanswered:
            try container.encode(OutcomeName.unanswered, forKey: .outcome)
        }
    }
    
    // MARK: - Private
}
