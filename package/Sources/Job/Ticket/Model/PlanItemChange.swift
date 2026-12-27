//
//  PlanItemChange.swift
//  Job
//
//  Created by JSilver on 12/28/26.
//

/// What is written on the item of a number, or on a new one.
public struct PlanItemChange: Equatable, Sendable {
    // MARK: - Property
    public let id: Int
    public let description: String?
    public let status: Status?
    
    // MARK: - Initializer
    public init(id: Int, description: String? = nil, status: Status? = nil) {
        self.id = id
        self.description = description
        self.status = status
    }
    
    // MARK: - Public
    // MARK: - Private
}
