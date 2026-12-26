//
//  WaitRequest.swift
//  Inbox
//
//  Created by JSilver on 12/25/26.
//

public struct WaitRequest: Equatable, Sendable {
    // MARK: - Property
    /// The revision the caller has seen.
    public let revision: Int
    
    // MARK: - Initializer
    public init(revision: Int) {
        self.revision = revision
    }
    
    // MARK: - Public
    // MARK: - Private
}
