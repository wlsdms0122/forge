//
//  Letter.swift
//  Mailbox
//
//  Created by JSilver on 12/26/26.
//

import Foundation

public struct Letter: Codable, Equatable, Identifiable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case id
        case from
        case sentAt = "sent_at"
        case text
    }
    
    // MARK: - Property
    public let id: LetterID
    public let from: Author
    public let sentAt: Date
    public let text: String
    
    // MARK: - Initializer
    init(id: LetterID, from: Author, sentAt: Date, text: String) {
        self.id = id
        self.from = from
        self.sentAt = sentAt
        self.text = text
    }
    
    // MARK: - Public
    // MARK: - Private
}
