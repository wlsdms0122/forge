//
//  Decoder+KnownKeys.swift
//  ForgeService
//
//  Created by JSilver on 12/25/26.
//

extension Decoder {
    /// The container under `Key`, refused where the object holds a key `Key` has no case for.
    public func container<Key: CodingKey & CaseIterable>(
        knowing keys: Key.Type
    ) throws -> KeyedDecodingContainer<Key> {
        let written = try container(keyedBy: AnyKey.self).allKeys
        let unknown = written.filter { key in Key(stringValue: key.stringValue) == nil }
        
        guard unknown.isEmpty else {
            let names = unknown.map { key in "'\(key.stringValue)'" }.sorted().joined(separator: ", ")
            let place = codingPath.last.map { key in " in '\(key.stringValue)'" } ?? ""
            
            throw MalformedPayload("unknown key \(names)\(place)")
        }
        
        return try container(keyedBy: keys)
    }
}
