//
//  TakenAnswer.swift
//  InboxCLI
//
//  Created by JSilver on 12/27/26.
//

import Foundation
import Inbox

/// An answer as its reader gets it, with what it is the answer to.
struct TakenAnswer: Encodable {
    private enum CodingKeys: String, CodingKey {
        case id
        case title
        case body
        case choices
        case subject
        case from
        case askedAt = "asked_at"
        case choice
        case text
        case remembered
        case answeredAt = "answered_at"
    }
    
    // MARK: - Property
    let id: String
    let title: String
    let body: String?
    let choices: [Choice]
    let subject: String?
    let from: Sender
    let askedAt: Date
    let choice: String?
    let text: String?
    let remembered: Bool
    let answeredAt: Date
    
    /// The UTF-16 units of its JSON in a list, the comma after it among them.
    var size: Int {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = .withoutEscapingSlashes
        
        // Texts, dates and a flag, which always encode.
        let data = (try? encoder.encode(self)) ?? Data()
        
        return String(decoding: data, as: UTF8.self).utf16.count + 1
    }
    
    // MARK: - Initializer
    init(_ entry: AnsweredQuestion) {
        self.id = entry.question.id
        self.title = entry.question.title
        self.body = entry.question.body
        self.choices = entry.question.choices
        self.subject = entry.question.subject
        self.from = entry.question.from
        self.askedAt = entry.question.askedAt
        self.choice = entry.answer.choice
        self.text = entry.answer.text
        self.remembered = entry.remembered
        self.answeredAt = entry.answeredAt
    }
    
    // MARK: - Public
    // MARK: - Private
}
