//
//  Reply.swift
//  Inbox
//
//  Created by JSilver on 12/25/26.
//

/// What goes back to the calls it settles.
public struct Reply: Equatable, Sendable {
    public enum Content: Equatable, Sendable {
        case answer(Answer, remembered: Bool)
        case left(Question.ID)
        case answers([AnsweredQuestion], remaining: Int)
        case ledger(Ledger)
        case done
        case refusal(Refusal)
    }
    
    // MARK: - Property
    public let calls: [String]
    public let content: Content
    
    // MARK: - Initializer
    public init(to calls: [String], _ content: Content) {
        self.calls = calls
        self.content = content
    }
    
    // MARK: - Public
    // MARK: - Private
}
