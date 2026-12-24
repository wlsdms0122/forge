//
//  SessionStoreError.swift
//  Forge
//
//  Created by JSilver on 11/22/26.
//

import Foundation

enum SessionStoreError: ForgeError {
    case invalidName(String)
    case notFound(String)
    case unreadable(String, reason: String)
    /// The file reads, and what it holds is no record of this version.
    case unrecognized(String, reason: String)
    case held(String)
    
    // MARK: - Property
    var message: String {
        switch self {
        case let .invalidName(name):
            "session name must be path components of [A-Za-z0-9._-] with no leading dot,"
                + " no trailing '.json' and at most \(SessionName.maximumComponentLength)"
                + " characters, joined by '/': '\(name)'"
        
        case let .notFound(name):
            "session not found: \(name)"
        
        case let .unreadable(name, reason):
            "session record present but unreadable: \(name) (\(reason));"
                + " `forge session delete \(name)` starts it over"
        
        case let .unrecognized(name, reason):
            "the record of session \(name) is not one this version of forge keeps (\(reason));"
                + " the next invoke that names it starts a new conversation"
        
        case let .held(name):
            "session is held: \(name)"
        }
    }
    
    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}
