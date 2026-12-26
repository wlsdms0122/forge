//
//  ValueBridge.swift
//  Forge
//
//  Created by JSilver on 8/9/26.
//

import Foundation
import Warp

// Converts between Warp's Value and Forge's JSONValue, where a verb's
// arguments and results meet the JSON that Forge's services and RPC speak.
enum ValueBridge {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Public
    static func value(_ json: JSONValue) throws -> Warp.Value {
        switch json {
        case .null:
            return .null

        case let .bool(bool):
            return .bool(bool)

        case let .int(int):
            return .int(int)

        case let .double(double):
            return .double(double)

        case let .string(string):
            return .string(string)

        case let .array(array):
            return .array(try array.map(value))

        case let .object(object):
            return .dictionary(
                try Value.Dictionary(
                    try object.map { key, field in (key: Value.string(key), value: try value(field)) }
                )
            )
        }
    }

    // The same, where the value goes to a place declared as `type`. JSON
    // writes one kind of number and the language has two, so an integer at a
    // Double is the Double it spells.
    static func value(
        _ json: JSONValue,
        as type: TypeExpression,
        in types: [Name: TypeDeclaration]
    ) throws -> Warp.Value {
        switch (type, json) {
        case let (.double, .int(int)):
            return .double(Double(int))

        case let (.optional(payload), _):
            return try value(json, as: payload, in: types)

        case let (.array(element), .array(array)):
            return .array(try array.map { item in try value(item, as: element, in: types) })

        case let (.variable(held), _):
            return try value(json, as: held, in: types)

        case let (.dictionary(name, entry), .object(object)):
            return .dictionary(
                try Value.Dictionary(
                    try object.map { key, field in
                        (key: self.key(key, as: name), value: try value(field, as: entry, in: types))
                    }
                )
            )

        case let (.named(name, _), _):
            switch types[name] {
            case let .alias(aliased)?:
                return try value(json, as: aliased, in: types)

            case let .enum(cases, _, _)?:
                return try value(json, asCaseOf: name, among: cases, in: types)

            case let .struct(fields, _, _)?:
                guard case let .object(written) = json else { return try value(json) }

                return try value(written, holding: fields, named: name, in: types) ?? value(json)

            case nil:
                return try value(json)
            }

        default:
            return try value(json)
        }
    }

    // The JSON of a value whose types are declared in `types`. A value of an
    // enum is known by its declaration alone: a case that carries nothing is
    // its name, and any other is an object of its fields under its name.
    static func json(_ value: Warp.Value, in types: [Name: TypeDeclaration]) throws -> JSONValue {
        switch value {
        case .null:
            return .null

        case let .bool(bool):
            return .bool(bool)

        case let .int(int):
            return .int(int)

        case let .double(double):
            return .double(double)

        case let .string(string):
            return .string(string)

        case let .bytes(bytes):
            return .array(bytes.map { byte in .int(Int(byte)) })

        case .procedure:
            throw UnwritableValue("a procedure has no JSON form")

        case let .array(array):
            return .array(try array.map { item in try json(item, in: types) })

        case let .dictionary(dictionary):
            var object: [String: JSONValue] = [:]

            for (key, field) in zip(dictionary.keys, dictionary.values) {
                let name = text(key)

                guard object[name] == nil else {
                    throw UnwritableValue("two keys of a dictionary write the one JSON key '\(name)'")
                }

                object[name] = try json(field, in: types)
            }

            return .object(object)

        case let .struct(instance):
            let fields = JSONValue.object(
                Dictionary(
                    try zip(instance.names, instance.values).map { name, field in
                        (name.spelling, try json(field, in: types))
                    },
                    uniquingKeysWith: { first, _ in first }
                )
            )

            guard let label = caseLabel(of: instance.name, in: types) else { return fields }

            return instance.isEmpty ? .string(label) : .object([label: fields])

        case let .existential(existential):
            return try json(existential.value, in: types)
        }
    }

    // The entries of a dictionary, under their names.
    static func fields(_ value: Warp.Value) throws -> [String: Warp.Value] {
        switch value {
        case let .dictionary(dictionary):
            return Dictionary(
                zip(dictionary.keys, dictionary.values).map { key, field in (text(key), field) },
                uniquingKeysWith: { first, _ in first }
            )

        case let .existential(existential):
            return try fields(existential.value)

        case let other:
            throw RunRefused("a dictionary was expected, and \(other.nominal) arrived")
        }
    }

    // The same, each value spelled as text.
    static func strings(_ value: Warp.Value) throws -> [String: String] {
        try fields(value).mapValues(text)
    }

    // A value spelled the way a command line or a template wants it: a string
    // as its characters, anything else in the language's own spelling.
    static func text(_ value: Warp.Value) -> String {
        Rendering(value).text()
    }

    // A number however the notation wrote it — `timeout: 30` reads as int, and
    // a step deadline does not care which spelling it arrived in.
    static func number(_ value: Warp.Value) -> Double? {
        switch value {
        case let .double(double):
            return double

        case let .int(integer):
            return Double(integer)

        default:
            return nil
        }
    }

    // A Codable payload carried through as data.
    static func value<T: Encodable>(_ payload: T) throws -> Warp.Value {
        try value(try JSONDecoder().decode(JSONValue.self, from: try JSONEncoder().encode(payload)))
    }

    // A value read back as a Codable payload: the other way of `value(_:)`.
    // A value of an enum in it is read as the object of its fields alone.
    static func decode<T: Decodable>(
        _ type: T.Type,
        from value: Warp.Value
    ) throws -> T {
        try JSONDecoder().decode(
            type,
            from: try JSONEncoder().encode(json(value, in: [:]))
        )
    }

    // MARK: - Private
    // The enum's value the JSON writes, in the form `json(_:in:)` writes one,
    // or the JSON as it stands where it writes none, which the slot refuses.
    private static func value(
        _ json: JSONValue,
        asCaseOf name: Name,
        among cases: [Name: [Name: TypeExpression]],
        in types: [Name: TypeDeclaration]
    ) throws -> Warp.Value {
        let label: String
        let written: [String: JSONValue]

        switch json {
        case let .string(text):
            (label, written) = (text, [:])

        case let .object(object):
            guard object.count == 1, let (key, fields) = object.first, let held = fields.objectValue, !held.isEmpty else {
                return try value(json)
            }

            (label, written) = (key, held)

        default:
            return try value(json)
        }

        guard let carried = cases.first(where: { carried in carried.key.spelling == label })?.value else {
            return try value(json)
        }

        return try value(written, holding: carried, named: try Name("\(name).\(label)"), in: types) ?? value(json)
    }

    // The structure of this name with the fields written, or nil where they
    // are not exactly the ones it declares.
    private static func value(
        _ written: [String: JSONValue],
        holding fields: [Name: TypeExpression],
        named name: Name,
        in types: [Name: TypeDeclaration]
    ) throws -> Warp.Value? {
        guard Set(fields.keys.map(\.spelling)) == Set(written.keys) else { return nil }

        return try Value.holding(
            try fields.map { field, type in
                (name: field, value: try value(written[field.spelling] ?? .null, as: type, in: types))
            },
            named: name
        )
    }

    // The key a JSON name spells, in the spelling `json(_:in:)` writes one,
    // or the name as it stands, which a slot of another type refuses.
    private static func key(_ name: String, as type: TypeExpression) -> Warp.Value {
        let key: Warp.Value?

        switch type {
        case .int:
            key = Int(name).map(Value.int)

        case .double:
            key = Double(name).map(Value.double)

        case .bool:
            key = Bool(name).map(Value.bool)

        default:
            key = nil
        }

        guard let key, text(key) == name else { return .string(name) }

        return key
    }

    // The name of the case a value under this name is of, or nil where it is a
    // struct. A case's value is spelled by the enum's name, a dot and the case.
    private static func caseLabel(of name: Name, in types: [Name: TypeDeclaration]) -> String? {
        guard
            let dot = name.spelling.lastIndex(of: "."),
            let owner = try? Name(String(name.spelling[..<dot])),
            let label = try? Name(String(name.spelling[name.spelling.index(after: dot)...])),
            case let .enum(cases, _, _)? = types[owner],
            cases[label] != nil
        else {
            return nil
        }

        return label.spelling
    }
}
