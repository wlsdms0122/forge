//
//  SessionDeleteMethod.swift
//  Forge
//
//  Created by JSilver on 11/22/26.
//

import Foundation

struct SessionDeleteMethod: Sendable {
    // MARK: - Property
    let store: SessionStore
    
    // MARK: - Initializer
    init(store: SessionStore) {
        self.store = store
    }
    
    // MARK: - Public
    func handle(_ request: RPCRequest) async throws -> JSONValue {
        guard let text = request.params["name"]?.stringValue, !text.isEmpty else {
            throw ProtocolError("session.delete: 'name' (string) required")
        }
        
        let name = try SessionName(text)
        
        try await store.delete(name)
        
        return ["name": .string(name.rawValue), "deleted": true]
    }
    
    // MARK: - Private
}
