//
//  PlanItem.swift
//  Job
//
//  Created by JSilver on 12/28/26.
//

/// A step of the work.
public struct PlanItem: Codable, Equatable, Sendable {
    // MARK: - Property
    public let id: Int
    public internal(set) var desc: String
    public internal(set) var status: Status?
    
    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}
