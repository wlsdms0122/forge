//
//  OutputSpec.swift
//  Forge
//
//  Created by JSilver on 8/9/26.
//

import Foundation

struct OutputSpec: Sendable, Equatable {
    enum Extractor: Sendable, Equatable {
        case path(JSONPath)
        case regex(NSRegularExpression)
        case line(Int)
    }
    
    enum CoerceType: String, Sendable, Decodable, Equatable {
        case string
        case int
        case float
        case bool
        case json
        
        /// The value as one of this type, or nil where it is none: `json` takes
        /// the value itself, and any other what the value's text spells.
        func read(_ value: JSONValue) -> JSONValue? {
            switch self {
            case .json:
                return value
            
            case .string:
                return .string(Self.text(of: value))
            
            case .int:
                return Int(Self.word(of: value)).map(JSONValue.int)
            
            case .float:
                let word = Self.word(of: value)
                
                // `Double` reads hexadecimal and the names of what is not finite too.
                guard
                    word.allSatisfy({ character in "+-.0123456789eE".contains(character) }),
                    let number = Double(word),
                    number.isFinite
                else {
                    return nil
                }
                
                return .double(number)
            
            case .bool:
                switch Self.word(of: value).lowercased() {
                case "true", "yes", "1":
                    return .bool(true)
                
                case "false", "no", "0":
                    return .bool(false)
                
                default:
                    return nil
                }
            }
        }
        
        private static func word(of value: JSONValue) -> String {
            text(of: value).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        
        private static func text(of value: JSONValue) -> String {
            value.stringValue ?? (try? value.text()) ?? ""
        }
    }
    
    // MARK: - Property
    let extractor: Extractor
    let type: CoerceType
    /// What stands where no value is found, as `type` reads it, or null.
    let `default`: JSONValue?
    
    var canOmit: Bool { `default` != nil }
    
    // MARK: - Initializer
    init(
        extractor: Extractor,
        type: CoerceType = .string,
        default: JSONValue? = nil
    ) {
        self.extractor = extractor
        self.type = type
        self.default = `default`
    }
    
    // MARK: - Public
    // MARK: - Private
}

// A declaration that is no extractor is the workflow's defect, refused here
// with `OutputDeclarationError` before any text is read.
extension OutputSpec: Decodable {
    private enum CodingKeys: String, CodingKey, CaseIterable {
        case path
        case regex
        case line
        case type
        case `default`
    }
    
    init(from decoder: Decoder) throws {
        let name = (["outputs"] + decoder.codingPath.map(\.stringValue)).joined(separator: ".")
        
        if let expression = try? decoder.singleValueContainer().decode(String.self) {
            self.init(extractor: .path(try Self.path(expression, in: name)))
            
            return
        }
        
        let container: KeyedDecodingContainer<CodingKeys>
        
        do {
            try SpecGate.rejectUnknownKeys(in: decoder, known: CodingKeys.self, context: name)
            
            container = try decoder.container(keyedBy: CodingKeys.self)
        } catch let DecodingError.dataCorrupted(context) {
            throw OutputDeclarationError(context.debugDescription)
        } catch {
            throw OutputDeclarationError(
                "\(name): an extractor is a JSONPath, or a dictionary of path, regex or line"
                    + " with type and default"
            )
        }
        
        let extractors = [CodingKeys.path, .regex, .line].filter(container.contains)
        
        guard extractors.count == 1 else {
            throw OutputDeclarationError(
                "\(name): declare exactly one of path, regex and line, not"
                    + " \(extractors.isEmpty ? "none" : extractors.map(\.stringValue).joined(separator: " and "))"
            )
        }
        
        let extractor: Extractor
        
        switch extractors[0] {
        case .path:
            let expression = try Self.field(String.self, .path, of: container, in: name, is: "a JSONPath")
            
            extractor = .path(try Self.path(expression, in: name))
        
        case .regex:
            let pattern = try Self.field(String.self, .regex, of: container, in: name, is: "a regular expression")
            
            extractor = .regex(try Self.regex(pattern, in: name))
        
        default:
            extractor = .line(try Self.field(Int.self, .line, of: container, in: name, is: "an integer"))
        }
        
        let type = container.contains(.type)
            ? try Self.field(
                CoerceType.self,
                .type,
                of: container,
                in: name,
                is: "one of string, int, float, bool and json"
            )
            : .string
        
        self.init(
            extractor: extractor,
            type: type,
            default: container.contains(.default)
                ? try Self.fallback(container.decode(JSONValue.self, forKey: .default), as: type, in: name)
                : nil
        )
    }
    
    private static func fallback(
        _ value: JSONValue,
        as type: CoerceType,
        in name: String
    ) throws -> JSONValue {
        guard value != .null else { return .null }
        guard let read = type.read(value) else {
            throw OutputDeclarationError("\(name): `default` is no \(type.rawValue)")
        }
        
        return read
    }
    
    private static func field<Value: Decodable>(
        _ type: Value.Type,
        _ key: CodingKeys,
        of container: KeyedDecodingContainer<CodingKeys>,
        in name: String,
        is description: String
    ) throws -> Value {
        do {
            return try container.decode(type, forKey: key)
        } catch {
            throw OutputDeclarationError("\(name): `\(key.stringValue)` is \(description)")
        }
    }
    
    private static func path(_ expression: String, in name: String) throws -> JSONPath {
        do {
            return try JSONPath(expression)
        } catch {
            throw OutputDeclarationError("\(name): \(error)")
        }
    }
    
    private static func regex(_ pattern: String, in name: String) throws -> NSRegularExpression {
        do {
            return try NSRegularExpression(pattern: pattern, options: [.anchorsMatchLines])
        } catch {
            throw OutputDeclarationError("\(name): `\(pattern)` is no regular expression")
        }
    }
}
