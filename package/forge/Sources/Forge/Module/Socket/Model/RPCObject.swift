//
//  RPCObject.swift
//  Forge
//
//  Created by JSilver on 2026-12-27.
//

/// An object a request carries, read by its fields. A field of another type than
/// the one it is read as is refused, and a null one is left out. What the
/// method does not read is passed over.
struct RPCObject: Sendable {
    // MARK: - Property
    /// What the refusal of a field opens with.
    let context: String
    
    private let values: [String: JSONValue]
    
    // MARK: - Initializer
    init(_ values: [String: JSONValue], context: String) {
        self.context = context
        self.values = values.filter { _, value in value != .null }
    }
    
    // MARK: - Public
    subscript(name: String) -> JSONValue? { values[name] }
    
    func string(_ name: String) throws -> String? {
        try read(name, as: "a string", \.stringValue)
    }
    
    /// A text that says something. An empty one is left out.
    func text(_ name: String) throws -> String? {
        try string(name).flatMap { text in text.isEmpty ? nil : text }
    }
    
    func requiredText(_ name: String) throws -> String {
        guard let text = try? text(name) else {
            throw ProtocolError("\(context): '\(name)' (string) required")
        }
        
        return text
    }
    
    func integer(_ name: String) throws -> Int? {
        try read(name, as: "an integer", \.intValue)
    }
    
    func bool(_ name: String) throws -> Bool? {
        try read(name, as: "a bool", \.boolValue)
    }
    
    func array(_ name: String) throws -> [JSONValue]? {
        try read(name, as: "an array", \.arrayValue)
    }
    
    func object(_ name: String) throws -> [String: JSONValue]? {
        try read(name, as: "an object", \.objectValue)
    }
    
    /// The fields of the object under the name.
    func fields(_ name: String) throws -> RPCObject? {
        try object(name).map { object in RPCObject(object, context: "\(context): '\(name)'") }
    }
    
    // MARK: - Private
    private func read<Value>(
        _ name: String,
        as type: String,
        _ value: (JSONValue) -> Value?
    ) throws -> Value? {
        guard let field = values[name] else { return nil }
        
        guard let value = value(field) else {
            throw ProtocolError("\(context): '\(name)' must be \(type)")
        }
        
        return value
    }
}
