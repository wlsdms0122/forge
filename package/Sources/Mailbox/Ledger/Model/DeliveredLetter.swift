//
//  DeliveredLetter.swift
//  Mailbox
//
//  Created by JSilver on 12/26/26.
//

import Foundation

/// Written as the letter's own fields with those of its delivery beside them.
public struct DeliveredLetter: Codable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case to
        case takenAt = "taken_at"
        case takenFrom = "taken_from"
    }
    
    // MARK: - Property
    public let letter: Letter
    /// The name it was sent to.
    public let to: String
    public let takenAt: Date
    public let takenFrom: Caller
    
    // MARK: - Initializer
    init(letter: Letter, to: String, takenAt: Date, takenFrom: Caller) {
        self.letter = letter
        self.to = to
        self.takenAt = takenAt
        self.takenFrom = takenFrom
    }
    
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        
        self.letter = try Letter(from: decoder)
        self.to = try container.decode(String.self, forKey: .to)
        self.takenAt = try container.decode(Date.self, forKey: .takenAt)
        self.takenFrom = try container.decode(Caller.self, forKey: .takenFrom)
    }
    
    // MARK: - Public
    public func encode(to encoder: any Encoder) throws {
        try letter.encode(to: encoder)
        
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(to, forKey: .to)
        try container.encode(takenAt, forKey: .takenAt)
        try container.encode(takenFrom, forKey: .takenFrom)
    }
    
    // MARK: - Private
}
