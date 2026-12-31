//
//  ProviderStatusMethod.swift
//  Forge
//
//  Created by JSilver on 12/31/26.
//

import Foundation

struct ProviderStatusMethod: Sendable {
    // MARK: - Property
    let store: ProviderStatusStore
    
    // MARK: - Initializer
    init(store: ProviderStatusStore) {
        self.store = store
    }
    
    // MARK: - Public
    func handle(_ request: RPCRequest) async throws -> JSONValue {
        let name = try request.fields.string("name")
        
        if let name, name.isEmpty {
            throw ProtocolError("provider.status: 'name' must not be empty")
        }
        
        let providers = try await store.status(name: name).map { status in status.json() }
        
        return ["providers": .array(providers)]
    }
    
    // MARK: - Private
}
