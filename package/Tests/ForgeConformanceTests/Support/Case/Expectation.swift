//
//  Expectation.swift
//  ForgeConformanceTests
//
//  Created by JSilver on 12/27/26.
//

import Foundation
import Yams

/// What a value has to be.
indirect enum Expectation: Sendable {
    /// The value itself.
    case value(Value)
    /// A list of just these, in order.
    case list([Expectation])
    /// Fields that are there beside whatever others are.
    case fields([String: Expectation])
    /// Just these fields.
    case only([String: Expectation])
    /// A list that holds each of these somewhere.
    case holding([Expectation])
    /// A text the regular expression is found in.
    case matching(String)
    /// Anything that is there, null included.
    case present
    /// Nothing: a field that is not there, or a line that does not come because
    /// what says them has ended.
    case absent
    /// Anything but this.
    case other(Expectation)
    
    // MARK: - Property
    // MARK: - Initializer
    init(_ node: Node) throws {
        switch node.tag.rawValue {
        case "!only":
            self = .only(try node.entries().mapValues(Expectation.init))
        
        case "!holding":
            guard case let .sequence(sequence) = node else { throw ConformanceError("`!holding` stands on a list") }
            
            self = .holding(try sequence.map(Expectation.init))
        
        case "!matching":
            self = .matching(try node.text())
        
        case "!present":
            self = .present
        
        case "!absent":
            self = .absent
        
        case "!other":
            self = .other(.value(.text(try node.text())))
        
        case let tag where tag.hasPrefix("!"):
            throw ConformanceError("`\(tag)` is no expectation")
        
        default:
            switch node {
            case .mapping:
                self = .fields(try node.entries().mapValues(Expectation.init))
            
            case let .sequence(sequence):
                self = .list(try sequence.map(Expectation.init))
            
            default:
                self = .value(try Value(node))
            }
        }
    }
    
    // MARK: - Public
    /// How the value is not what is expected, or null where it is.
    func difference(of value: Value?, kept: [String: Value], at path: String = "it") -> String? {
        if case .absent = self { return value.map { value in "\(path) is \(value.json), and nothing is expected" } }
        
        guard let value else { return "\(path) is not there" }
        
        switch self {
        case let .value(expected):
            let expected = expected.filled(with: kept)
            
            return value == expected ? nil : "\(path) is \(value.json), not \(expected.json)"
        
        case let .list(expected):
            guard case let .list(list) = value, list.count == expected.count else {
                return "\(path) is \(value.json), not a list of \(expected.count)"
            }
            
            return zip(expected, list).enumerated().lazy.compactMap { index, pair in
                pair.0.difference(of: pair.1, kept: kept, at: "\(path).\(index)")
            }.first
        
        case let .fields(expected):
            return Self.difference(of: value, from: expected, kept: kept, at: path)
        
        case let .only(expected):
            if
                case let .fields(fields) = value,
                let other = fields.keys.sorted().first(where: { name in expected[name] == nil })
            {
                return "\(path) has `\(other)`: \(value.json)"
            }
            
            return Self.difference(of: value, from: expected, kept: kept, at: path)
        
        case let .holding(expected):
            guard case let .list(list) = value else { return "\(path) is \(value.json), not a list" }
            
            let missing = expected.indices.first { index in
                !list.contains { value in expected[index].difference(of: value, kept: kept) == nil }
            }
            
            return missing.map { index in "\(path) holds nothing like its expected \(index): \(value.json)" }
        
        case let .matching(pattern):
            guard
                case let .text(text) = value,
                text.range(of: pattern.filled(with: kept), options: .regularExpression) != nil
            else { return "\(path) is \(value.json), not like `\(pattern)`" }
            
            return nil
        
        case let .other(expected):
            return expected.difference(of: value, kept: kept) == nil ? "\(path) is \(value.json)" : nil
        
        case .present, .absent:
            return nil
        }
    }
    
    // MARK: - Private
    private static func difference(
        of value: Value,
        from expected: [String: Expectation],
        kept: [String: Value],
        at path: String
    ) -> String? {
        guard case let .fields(fields) = value else { return "\(path) is \(value.json), not an object" }
        
        return expected.sorted { left, right in left.key < right.key }.lazy.compactMap { name, expectation in
            expectation.difference(of: fields[name], kept: kept, at: "\(path).\(name)")
                .map { difference in fields[name] == nil ? "\(difference) in \(value.json)" : difference }
        }.first
    }
}
