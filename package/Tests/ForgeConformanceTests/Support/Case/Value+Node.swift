//
//  Value+Node.swift
//  ForgeConformanceTests
//
//  Created by JSilver on 12/27/26.
//

import Yams

extension Value {
    /// The plain value a part of a case writes. A tag is an expectation's, and
    /// has no place in what a daemon is told.
    init(_ node: Node) throws {
        switch node {
        case let .mapping(mapping):
            self = .fields(try Dictionary(uniqueKeysWithValues: mapping.map { key, value in
                (try key.text(), try Value(value))
            }))
        
        case let .sequence(sequence):
            self = .list(try sequence.map(Value.init))
        
        case let .scalar(scalar):
            switch node.any {
            case let bool as Bool:
                self = .bool(bool)
            
            case let integer as Int:
                self = .number(Double(integer))
            
            case let number as Double:
                self = .number(number)
            
            case let text as String:
                self = .text(text)
            
            default:
                // A date is the text it was written as.
                self = node.null == nil ? .text(scalar.string) : .null
            }
        
        case .alias:
            throw ConformanceError("a case writes no alias")
        }
    }
}
