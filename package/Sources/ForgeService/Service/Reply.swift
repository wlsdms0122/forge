//
//  Reply.swift
//  ForgeService
//
//  Created by JSilver on 12/26/26.
//

/// What goes back to the calls it answers: a result, or an error that says why
/// there is none.
public struct Reply {
    enum Content {
        case result(any Encodable)
        case error(String)
    }
    
    // MARK: - Property
    let calls: [String]
    let content: Content
    
    // MARK: - Initializer
    /// `result` is one that is written as a JSON object: forge takes no other.
    public init(to calls: [String], result: any Encodable) {
        self.calls = calls
        self.content = .result(result)
    }
    
    public init(to calls: [String], error: String) {
        self.calls = calls
        self.content = .error(error)
    }
    
    // MARK: - Public
    // MARK: - Private
}
