//
//  Wire.swift
//  ForgeService
//
//  Created by JSilver on 12/25/26.
//

import Foundation

/// How a value is spelled as JSON, to forge and in a file alike.
struct Wire {
    /// How much of a date is written.
    enum Precision {
        case second
        /// All there is of it.
        case exact
    }
    
    // MARK: - Property
    private let precision: Precision
    
    // MARK: - Initializer
    init(precision: Precision = .second) {
        self.precision = precision
    }
    
    // MARK: - Public
    /// One line: a newline within a text is escaped.
    func data(from value: some Encodable) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = switch precision {
        case .second: .iso8601
        case .exact: .custom { date, encoder in
            var container = encoder.singleValueContainer()
            
            try container.encode(Self.text(of: date))
        }
        }
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        
        return try encoder.encode(value)
    }
    
    func value<Value: Decodable>(_ type: Value.Type, from data: Data) throws -> Value {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = switch precision {
        case .second: .iso8601
        case .exact: .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            
            return try Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(text)
        }
        }
        
        return try decoder.decode(type, from: data)
    }
    
    // MARK: - Private
    /// In nanoseconds, which are finer than a `Date` of this age holds.
    private static func text(of date: Date) -> String {
        let seconds = date.timeIntervalSinceReferenceDate.rounded(.down)
        let nanoseconds = ((date.timeIntervalSinceReferenceDate - seconds) * 1_000_000_000).rounded()
        let whole = Date(timeIntervalSinceReferenceDate: seconds).formatted(.iso8601)
        
        return whole.dropLast() + String(format: ".%09dZ", Int(nanoseconds))
    }
}
