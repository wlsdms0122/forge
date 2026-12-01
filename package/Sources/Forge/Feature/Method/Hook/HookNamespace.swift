//
//  HookNamespace.swift
//  Forge
//
//  Created by JSilver on 12/1/26.
//

import Foundation

// The `hook.*` methods and what each caller presents.
struct HookNamespace: Sendable {
    // MARK: - Property
    let methods: [RPCMethod]

    // MARK: - Initializer
    init(relay: BackendHookRelay) {
        let call = HookCallMethod(relay: relay)

        self.methods = [
            RPCMethod("hook.call", .unary(.token) { request, _ in
                try await call.handle(request)
            })
        ]
    }

    // MARK: - Public
    // MARK: - Private
}
