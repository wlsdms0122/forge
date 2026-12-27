//
//  RunRecord.swift
//  Job
//
//  Created by JSilver on 12/28/26.
//

import Foundation

/// A run that took the ticket up.
public struct RunRecord: Codable, Equatable, Sendable {
    public enum Result: String, Codable, Sendable {
        case ok
        case failed
        case unknown
    }
    
    private enum CodingKeys: String, CodingKey {
        case run
        case attachedAt = "attached_at"
        case endedAt = "ended_at"
        case result
        case error
    }
    
    // MARK: - Property
    public let run: String
    public let attachedAt: Date
    public private(set) var endedAt: Date?
    /// Nil while the run goes.
    public private(set) var result: Result?
    public private(set) var error: RunFailure?
    
    // MARK: - Initializer
    init(run: String, attachedAt: Date) {
        self.run = run
        self.attachedAt = attachedAt
    }
    
    // MARK: - Public
    mutating func end(as outcome: Outcome) {
        switch outcome {
        case let .returned(date):
            result = .ok
            endedAt = date
        
        case let .failed(date, failure):
            result = .failed
            endedAt = date
            error = failure
        
        case .unknown:
            result = .unknown
        }
    }
    
    // MARK: - Private
}
