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
    public let desc: String?
    public let status: Status?
    
    // MARK: - Initializer
    public init(id: Int, desc: String? = nil, status: Status? = nil) {
        self.id = id
        self.desc = desc
        self.status = status
    }
    
    // MARK: - Public
    // MARK: - Private
}
