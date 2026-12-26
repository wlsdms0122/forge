//
//  ForgetRequest.swift
//  Inbox
//
//  Created by JSilver on 12/25/26.
//

public struct ForgetRequest: Equatable, Sendable {
    // MARK: - Property
    public let group: String
    /// Nil forgets the whole group.
    public let subject: String?
    
    // MARK: - Initializer
    public init(group: String, subject: String? = nil) {
        self.group = group
        self.subject = subject
    }
    
    // MARK: - Public
    // MARK: - Private
}
