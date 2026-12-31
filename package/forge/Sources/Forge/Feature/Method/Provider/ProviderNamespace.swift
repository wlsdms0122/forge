//
//  ProviderNamespace.swift
//  Forge
//
//  Created by JSilver on 12/31/26.
//

import Foundation

struct ProviderNamespace: Sendable {
    // MARK: - Property
    let methods: [RPCMethod]
    
    // MARK: - Initializer
    init(store: ProviderStatusStore) {
        let status = ProviderStatusMethod(store: store)
        
        self.methods = [
            RPCMethod("provider.status", .unary(.token) { request, _ in
                try await status.handle(request)
            })
        ]
    }
    
    // MARK: - Public
    // MARK: - Private
}
