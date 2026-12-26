//
//  AnswerResult.swift
//  InboxCLI
//
//  Created by JSilver on 12/26/26.
//

/// What the one who asked gets.
struct AnswerResult: Encodable {
    // MARK: - Property
    let choice: String?
    let text: String?
    let remembered: Bool
    
    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}
