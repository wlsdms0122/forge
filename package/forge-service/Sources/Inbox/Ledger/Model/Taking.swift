//
//  Taking.swift
//  Inbox
//
//  Created by JSilver on 12/27/26.
//

import Foundation

/// How the answer of a question that was left got to its reader.
public struct Taking: Codable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case answeredAt = "answered_at"
        case takenFrom = "taken_from"
    }
    
    // MARK: - Property
    public let answeredAt: Date
    public let takenFrom: Sender
    
    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}
