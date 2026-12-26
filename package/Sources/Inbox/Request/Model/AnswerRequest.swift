//
//  AnswerRequest.swift
//  Inbox
//
//  Created by JSilver on 12/25/26.
//

public struct AnswerRequest: Equatable, Sendable {
    // MARK: - Property
    public let id: String
    public let answer: Answer
    public let remember: Bool
    
    // MARK: - Initializer
    public init(id: String, answer: Answer, remember: Bool = false) {
        self.id = id
        self.answer = answer
        self.remember = remember
    }
    
    // MARK: - Public
    // MARK: - Private
}
