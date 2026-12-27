//
//  RunFailure.swift
//  Job
//
//  Created by JSilver on 12/28/26.
//

public struct RunFailure: Codable, Equatable, Sendable {
    // MARK: - Property
    public let type: String
    public let message: String
    
    // MARK: - Initializer
    public init(type: String, message: String) {
        self.type = type
        self.message = message
    }
    
    // MARK: - Public
    // MARK: - Private
}
