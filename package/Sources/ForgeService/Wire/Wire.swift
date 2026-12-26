//
//  Wire.swift
//  ForgeService
//
//  Created by JSilver on 12/25/26.
//

import Foundation

/// How a value is spelled as JSON, to forge and in a file alike.
struct Wire {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Public
    /// One line: a newline within a text is escaped.
    func data(from value: some Encodable) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        
        return try encoder.encode(value)
    }
    
    func value<Value: Decodable>(_ type: Value.Type, from data: Data) throws -> Value {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        
        return try decoder.decode(type, from: data)
    }
    
    // MARK: - Private
}
