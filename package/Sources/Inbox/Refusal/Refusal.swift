//
//  Refusal.swift
//  Inbox
//
//  Created by JSilver on 12/25/26.
//

/// Why a request was not carried out. A refused request changes nothing.
public enum Refusal: Error, Equatable, CustomStringConvertible {
    case unknownQuestion(id: String)
    case alreadyClosed(id: String)
    case asked(id: String)
    case sentByRun(runID: String)
    case unfitAnswer(String)
    case notRememberable(id: String)
    case nothingRemembered(group: String, subject: String?)
    
    // MARK: - Property
    public var description: String {
        switch self {
        case let .unknownQuestion(id):
            "no question '\(id)'"
        
        case let .alreadyClosed(id):
            "question '\(id)' is already closed"
        
        case let .asked(id):
            "question '\(id)' was asked, and is withdrawn as its asker stops waiting"
        
        case let .sentByRun(runID):
            "a question is not settled by a run (run_id '\(runID)')"
        
        case let .unfitAnswer(reason):
            "the answer does not fit the question: \(reason)"
        
        case let .notRememberable(id):
            "question '\(id)' has no group and subject to remember an answer under"
        
        case let .nothingRemembered(group, subject?):
            "nothing is remembered in group '\(group)' for subject '\(subject)'"
        
        case let .nothingRemembered(group, nil):
            "nothing is remembered in group '\(group)'"
        }
    }
    
    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}
