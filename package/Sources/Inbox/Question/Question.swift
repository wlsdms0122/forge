//
//  Question.swift
//  Inbox
//
//  Created by JSilver on 12/25/26.
//

import Foundation

public struct Question: Codable, Equatable, Identifiable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case id
        case group
        case title
        case body
        case choices
        case subject
        case from
        case askedAt = "asked_at"
        case isLeft = "left"
    }
    
    // MARK: - Property
    public let id: String
    public let group: String?
    public let title: String
    public let body: String?
    /// Empty where the answer is a text of its own.
    public let choices: [Choice]
    /// Two questions of one group with the same subject are the same question.
    public let subject: String?
    public let from: Sender
    public let askedAt: Date
    /// Whether it is kept for its own sake, and not for a caller that waits.
    public let isLeft: Bool
    
    // MARK: - Initializer
    public init(
        id: String,
        group: String?,
        title: String,
        body: String?,
        choices: [Choice],
        subject: String?,
        from: Sender,
        askedAt: Date,
        isLeft: Bool
    ) {
        self.id = id
        self.group = group
        self.title = title
        self.body = body
        self.choices = choices
        self.subject = subject
        self.from = from
        self.askedAt = askedAt
        self.isLeft = isLeft
    }
    
    /// A ledger of 0.14.0 says nothing of `left`: every question of it was asked.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        
        self.init(
            id: try container.decode(String.self, forKey: .id),
            group: try container.decodeIfPresent(String.self, forKey: .group),
            title: try container.decode(String.self, forKey: .title),
            body: try container.decodeIfPresent(String.self, forKey: .body),
            choices: try container.decode([Choice].self, forKey: .choices),
            subject: try container.decodeIfPresent(String.self, forKey: .subject),
            from: try container.decode(Sender.self, forKey: .from),
            askedAt: try container.decode(Date.self, forKey: .askedAt),
            isLeft: try container.decodeIfPresent(Bool.self, forKey: .isLeft) ?? false
        )
    }
    
    // MARK: - Public
    func check(_ answer: Answer) throws(Refusal) {
        guard !choices.isEmpty else {
            guard answer.choice == nil else {
                throw .unfitAnswer("it offers no choices and takes a text")
            }
            
            guard let text = answer.text, !text.isEmpty else {
                throw .unfitAnswer("it takes a text")
            }
            
            return
        }
        
        guard choices.contains(where: { choice in choice.id == answer.choice }) else {
            let offered = choices.map(\.id).joined(separator: ", ")
            
            throw .unfitAnswer("its choice is one of: \(offered)")
        }
    }
    
    // MARK: - Private
}
