//
//  Value.swift
//  ForgeConformanceTests
//
//  Created by JSilver on 12/27/26.
//

import Foundation

/// What a daemon is told and what it says, as JSON holds it. JSON tells no
/// integer from a whole number, so neither does this.
indirect enum Value: Sendable, Equatable, Codable {
    case null
    case bool(Bool)
    case number(Double)
    case text(String)
    case list([Value])
    case fields([String: Value])
    
    // MARK: - Property
    var json: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        
        return (try? encoder.encode(self)).map { data in String(decoding: data, as: UTF8.self) } ?? "unwritable"
    }
    
    // MARK: - Initializer
    /// A line that is not JSON is the text it is.
    init(line: String) {
        self = (try? JSONDecoder().decode(Value.self, from: Data(line.utf8))) ?? .text(line)
    }
    
    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        
        if container.decodeNil() {
            self = .null
        } else if let bool = try? container.decode(Bool.self) {
            self = .bool(bool)
        } else if let number = try? container.decode(Double.self) {
            self = .number(number)
        } else if let text = try? container.decode(String.self) {
            self = .text(text)
        } else if let list = try? container.decode([Value].self) {
            self = .list(list)
        } else {
            self = .fields(try container.decode([String: Value].self))
        }
    }
    
    // MARK: - Public
    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        
        switch self {
        case .null:
            try container.encodeNil()
        
        case let .bool(bool):
            try container.encode(bool)
        
        case let .number(number):
            try container.encode(number)
        
        case let .text(text):
            try container.encode(text)
        
        case let .list(list):
            try container.encode(list)
        
        case let .fields(fields):
            try container.encode(fields)
        }
    }
    
    /// The value at a dotted path, such as `result.runs.0.run_id`.
    func value(at path: String) -> Value? {
        path.split(separator: ".").reduce(self) { value, part in
            switch value {
            case let .fields(fields):
                return fields[String(part)]
            
            case let .list(list):
                return Int(part).flatMap { index in list.indices.contains(index) ? list[index] : nil }
            
            default:
                return nil
            }
        }
    }
    
    /// The value with each `<name>` of `kept` in its texts replaced. A text that
    /// is nothing else becomes the kept value itself.
    func filled(with kept: [String: Value]) -> Value {
        switch self {
        case let .text(text):
            if text.hasPrefix("<"), text.hasSuffix(">"), let value = kept[String(text.dropFirst().dropLast())] {
                return value
            }
            
            return .text(text.filled(with: kept))
        
        case let .list(list):
            return .list(list.map { value in value.filled(with: kept) })
        
        case let .fields(fields):
            return .fields(fields.mapValues { value in value.filled(with: kept) })
        
        default:
            return self
        }
    }
    
    // MARK: - Private
}
