//
//  TakeResult.swift
//  InboxCLI
//
//  Created by JSilver on 12/27/26.
//

struct TakeResult: Encodable {
    // MARK: - Property
    let answers: [TakenAnswer]
    let remaining: Int
    
    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}
