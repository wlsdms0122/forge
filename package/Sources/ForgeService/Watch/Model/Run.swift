//
//  Run.swift
//  ForgeService
//
//  Created by JSilver on 12/28/26.
//

import Foundation

/// A run as forge tells of it.
public struct Run: Decodable, Equatable, Sendable {
    public struct End: Equatable, Sendable {
        // MARK: - Property
        public let date: Date
        /// Nil where the run returned.
        public let failure: Failure?
        
        // MARK: - Initializer
        public init(date: Date, failure: Failure?) {
            self.date = date
            self.failure = failure
        }
        
        // MARK: - Public
        // MARK: - Private
    }
    
    public struct Failure: Codable, Equatable, Sendable {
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
    
    private enum CodingKeys: String, CodingKey {
        case id = "run_id"
        case state
        case endedAt = "ended_at"
        case error
    }
    
    // MARK: - Property
    public let id: String
    /// Nil while the run goes.
    public let end: End?
    
    // MARK: - Initializer
    public init(id: String, end: End?) {
        self.id = id
        self.end = end
    }
    
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        
        self.id = try container.decode(String.self, forKey: .id)
        
        guard try container.decode(String.self, forKey: .state) == "ended" else {
            self.end = nil
            
            return
        }
        
        self.end = End(
            date: Date(timeIntervalSince1970: try container.decode(Double.self, forKey: .endedAt)),
            failure: try container.decodeIfPresent(Failure.self, forKey: .error)
        )
    }
    
    // MARK: - Public
    // MARK: - Private
}
