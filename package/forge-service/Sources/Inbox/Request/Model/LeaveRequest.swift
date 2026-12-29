//
//  LeaveRequest.swift
//  Inbox
//
//  Created by JSilver on 12/27/26.
//

public struct LeaveRequest: Equatable, Sendable {
    // MARK: - Property
    public let title: String
    public let body: String?
    public let choices: [Choice]
    /// What its answer waits under.
    public let group: String
    public let subject: String?
    
    // MARK: - Initializer
    public init(
        title: String,
        body: String? = nil,
        choices: [Choice],
        group: String,
        subject: String? = nil
    ) {
        self.title = title
        self.body = body
        self.choices = choices
        self.group = group
        self.subject = subject
    }
    
    // MARK: - Public
    // MARK: - Private
}
