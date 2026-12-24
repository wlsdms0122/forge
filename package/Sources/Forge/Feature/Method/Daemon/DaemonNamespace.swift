//
//  DaemonNamespace.swift
//  Forge
//
//  Created by JSilver on 10/25/26.
//

import Foundation

/// The `daemon.*` methods and what each caller presents.
struct DaemonNamespace: Sendable {
    // MARK: - Property
    let methods: [RPCMethod]
    
    // MARK: - Initializer
    init(status: DaemonStatusMethod, reload: DaemonReloadMethod) {
        self.methods = [
            RPCMethod("daemon.status", .open { request in
                try await status.handle(request)
            }),
            RPCMethod("daemon.reload", .unary(.operator) { request, claims in
                try await reload.handle(request, claims: claims)
            })
        ]
    }
    
    // MARK: - Public
    // MARK: - Private
}
