//
//  Origin.swift
//  Mailbox
//
//  Created by JSilver on 12/26/26.
//

/// What started the run a call came from.
public struct Origin: Codable, Equatable, Sendable {
    // MARK: - Property
    public let kind: String
    public let id: String?
    
    // MARK: - Initializer
    public init(kind: String, id: String? = nil) {
        self.kind = kind
        self.id = id
    }
    
    // MARK: - Public
    // MARK: - Private
}
