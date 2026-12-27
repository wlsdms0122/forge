//
//  Author.swift
//  Job
//
//  Created by JSilver on 12/28/26.
//

/// Who changed a ticket.
public struct Author: Codable, Equatable, Sendable {
    // MARK: - Property
    /// Nil where it is not known.
    public let principal: String?
    /// The run it was done from, nil where it was done from none.
    public let run: String?
    
    // MARK: - Initializer
    public init(principal: String?, run: String?) {
        self.principal = principal
        self.run = run
    }
    
    // MARK: - Public
    // MARK: - Private
}
