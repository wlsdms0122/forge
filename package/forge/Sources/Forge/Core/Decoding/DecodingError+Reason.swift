//
//  DecodingError+Reason.swift
//  Forge
//
//  Created by JSilver on 12/31/26.
//

import Foundation

extension DecodingError {
    /// What is missing or wrong and at which key, in a line for whoever wrote
    /// what was decoded.
    var reason: String {
        switch self {
        case let .keyNotFound(key, context):
            return "\(Self.place(context.codingPath + [key])) required"
        
        case let .typeMismatch(type, context), let .valueNotFound(type, context):
            return "\(Self.place(context.codingPath)) must be \(Self.noun(for: type))"
        
        case let .dataCorrupted(context):
            guard !context.codingPath.isEmpty else { return context.debugDescription }
            
            return "\(Self.place(context.codingPath)): \(context.debugDescription)"
        
        @unknown default:
            return "\(self)"
        }
    }
    
    private static func place(_ path: [any CodingKey]) -> String {
        guard !path.isEmpty else { return "the top level" }
        
        let keys = path.reduce(into: "") { text, key in
            if let index = key.intValue {
                text += "[\(index)]"
            } else {
                text += text.isEmpty ? key.stringValue : ".\(key.stringValue)"
            }
        }
        
        return "'\(keys)'"
    }
    
    private static func noun(for type: any Any.Type) -> String {
        let name = String(describing: type)
        
        if name.contains("Dictionary") { return "an object" }
        if name.contains("Array") { return "an array" }
        if name.contains("String") { return "a string" }
        if name.contains("Bool") { return "a boolean" }
        if name.contains("Int") || name.contains("Double") || name.contains("Float") { return "a number" }
        
        return "of type \(name)"
    }
}
