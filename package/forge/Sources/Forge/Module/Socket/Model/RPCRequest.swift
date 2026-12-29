//
//  RPCRequest.swift
//  Forge
//
//  Created by JSilver on 8/9/26.
//

import Foundation

struct RPCRequest: Sendable {
    // MARK: - Property
    let id: String
    let method: String
    let fields: RPCObject

    // MARK: - Initializer
    init(id: String, method: String, params: [String: JSONValue]) {
        self.id = id
        self.method = method
        self.fields = RPCObject(params, context: method)
    }

    // MARK: - Public
    static func decode(_ data: Data) throws -> RPCRequest {
        guard let request = object(in: data) else {
            throw ProtocolError("malformed JSON line")
        }

        guard let id = id(in: data) else {
            throw ProtocolError("missing or empty 'id'")
        }

        guard let method = request["method"]?.stringValue, !method.isEmpty else {
            throw ProtocolError("missing or empty 'method'")
        }

        let params: [String: JSONValue]
        
        switch request["params"] {
        case let .object(object):
            params = object
        
        case nil, .null:
            params = [:]
        
        default:
            throw ProtocolError("'params' must be an object")
        }

        return RPCRequest(id: id, method: method, params: params)
    }

    // The id a line carries, whether or not the rest of it is a request.
    static func id(in data: Data) -> String? {
        guard let id = object(in: data)?["id"]?.stringValue, !id.isEmpty else { return nil }

        return id
    }

    // MARK: - Private
    private static func object(in data: Data) -> JSONValue? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }

        return try? JSONValue(jsonObject: object)
    }
}
