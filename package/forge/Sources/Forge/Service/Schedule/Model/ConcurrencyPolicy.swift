//
//  ConcurrencyPolicy.swift
//  Forge
//
//  Created by JSilver on 8/9/26.
//

import Foundation

enum ConcurrencyPolicy: String, Sendable, Codable, Equatable {
    case queue
    case skip
    case replace
    
    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        
        guard let policy = Self(rawValue: text) else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "must be one of queue|skip|replace, given '\(text)'"
            )
        }
        
        self = policy
    }
}
