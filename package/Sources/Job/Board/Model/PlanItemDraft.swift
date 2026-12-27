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
    public let desc: String
    public let status: Status?
    
    // MARK: - Initializer
    public init(id: Int? = nil, desc: String, status: Status? = nil) {
        self.id = id
        self.desc = desc
        self.status = status
    }
    
    // MARK: - Public
    // MARK: - Private
}
