//
//  Node+Reading.swift
//  ForgeConformanceTests
//
//  Created by JSilver on 12/27/26.
//

import Yams

extension Node {
    func text() throws -> String {
        guard case let .scalar(scalar) = self else { throw ConformanceError("a text is expected") }
        
        return scalar.string
    }
    
    func texts() throws -> [String] {
        guard case let .sequence(sequence) = self else { throw ConformanceError("a list of texts is expected") }
        
        return try sequence.map { node in try node.text() }
    }
    
    /// The entries of a mapping under the keys it may write.
    func entries(of known: [String]? = nil) throws -> [String: Node] {
        guard case let .mapping(mapping) = self else { throw ConformanceError("a mapping is expected") }
        
        let entries = Dictionary(uniqueKeysWithValues: try mapping.map { key, value in (try key.text(), value) })
        
        if let known, let unknown = entries.keys.first(where: { key in !known.contains(key) }) {
            throw ConformanceError("`\(unknown)` is none of \(known.joined(separator: ", "))")
        }
        
        return entries
    }
    
    func textEntries() throws -> [String: String] {
        try entries().mapValues { node in try node.text() }
    }
}
