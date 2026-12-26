//
//  Refusal.swift
//  Mailbox
//
//  Created by JSilver on 12/26/26.
//

/// Why a letter was not taken in. A refused letter changes nothing.
public enum Refusal: Error, Equatable, CustomStringConvertible {
    case tooLong(count: Int, limit: Int)
    case nameTooLong(count: Int, limit: Int)
    
    // MARK: - Property
    public var description: String {
        switch self {
        case let .tooLong(count, limit):
            "a letter's text is at most \(limit) UTF-16 units, and this one is \(count): "
                + "keep what is long in a file and send its path"
        
        case let .nameTooLong(count, limit):
            "a name is at most \(limit) UTF-16 units, and this one is \(count)"
        }
    }
    
    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}
