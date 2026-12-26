//
//  Choice.swift
//  Inbox
//
//  Created by JSilver on 12/25/26.
//

public struct Choice: Codable, Equatable, Identifiable, Sendable {
    // MARK: - Property
    public let id: String
    public let title: String
    
    // MARK: - Initializer
    public init(id: String, title: String) {
        self.id = id
        self.title = title
    }
    
    // MARK: - Public
    // MARK: - Private
}
