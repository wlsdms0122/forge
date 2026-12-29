//
//  Answer.swift
//  Inbox
//
//  Created by JSilver on 12/25/26.
//

public struct Answer: Codable, Equatable, Sendable {
    // MARK: - Property
    /// The `id` of one of the question's choices.
    public let choice: String?
    public let text: String?
    
    // MARK: - Initializer
    public init(choice: String? = nil, text: String? = nil) {
        self.choice = choice
        self.text = text
    }
    
    // MARK: - Public
    // MARK: - Private
}
