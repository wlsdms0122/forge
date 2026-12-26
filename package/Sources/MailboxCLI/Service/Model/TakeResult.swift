//
//  TakeResult.swift
//  MailboxCLI
//
//  Created by JSilver on 12/26/26.
//

struct TakeResult: Codable {
    // MARK: - Property
    let letters: [TakenLetter]
    /// How many more wait under the name.
    let remaining: Int
    
    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}
