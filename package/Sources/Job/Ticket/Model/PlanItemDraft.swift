//
//  PlanItemDraft.swift
//  Job
//
//  Created by JSilver on 12/28/26.
//

public struct PlanItemDraft: Equatable, Sendable {
    // MARK: - Property
    /// The next after the highest where it is nil.
    public let id: Int?
    public let description: String
    public let status: Status?
    
    // MARK: - Initializer
    public init(id: Int? = nil, description: String, status: Status? = nil) {
        self.id = id
        self.description = description
        self.status = status
    }
    
    // MARK: - Public
    // MARK: - Private
}
