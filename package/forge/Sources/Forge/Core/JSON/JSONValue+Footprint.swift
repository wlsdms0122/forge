//
//  JSONValue+Footprint.swift
//  Forge
//
//  Created by JSilver on 12/28/26.
//

import Foundation

extension JSONValue {
    private static let node = 48
    
    /// About how many bytes of memory the value takes.
    var footprint: Int {
        switch self {
        case .null, .bool, .int, .double:
            Self.node
        
        case let .string(string):
            Self.node + string.utf8.count
        
        case let .array(array):
            array.reduce(Self.node) { total, element in total + element.footprint }
        
        case let .object(object):
            object.reduce(Self.node) { total, member in
                total + Self.node + member.key.utf8.count + member.value.footprint
            }
        }
    }
}
