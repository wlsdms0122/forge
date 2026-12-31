//
//  JSONValue+Text.swift
//  Forge
//
//  Created by JSilver on 12/24/26.
//

import Foundation

extension JSONValue {
    /// The JSON bytes the value is written as, the keys of an object in order.
    package func jsonData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        
        return try encoder.encode(self)
    }
    
    /// The JSON the value is written as, the keys of an object in order.
    func text() throws -> String {
        String(decoding: try jsonData(), as: UTF8.self)
    }
}
