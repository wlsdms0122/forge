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
        let name = try SessionName(request.fields.requiredText("name"))
        
        try await store.delete(name)
        
        return ["name": .string(name.rawValue), "deleted": true]
    }
    
    // MARK: - Private
}
