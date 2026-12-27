//
//  PlanItem.swift
//  Job
//
//  Created by JSilver on 12/28/26.
//

/// A step of the work.
public struct PlanItem: Codable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case id
        case description = "desc"
        case status
    }
    
    // MARK: - Property
    public let id: Int
    public internal(set) var description: String
    public internal(set) var status: Status?
    
    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}
