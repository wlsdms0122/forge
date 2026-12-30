//
//  JSONValue+Text.swift
//  Forge
//
//  Created by JSilver on 12/24/26.
//

import Foundation

extension JSONValue {
    /// The JSON the value is written as, the keys of an object in order.
    func text() throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        
        return String(decoding: try encoder.encode(self), as: UTF8.self)
    }
}
