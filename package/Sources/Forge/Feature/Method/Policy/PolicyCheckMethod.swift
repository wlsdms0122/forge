//
//  PolicyCheckMethod.swift
//  Forge
//
//  Created by JSilver on 8/9/26.
//

import Foundation

struct PolicyCheckMethod: Sendable {
    // MARK: - Property
    let store: PolicyStore

    // MARK: - Initializer
    init(store: PolicyStore) {
        self.store = store
    }

    // MARK: - Public
    func handle(_ request: RPCRequest) async throws -> JSONValue {
        let principal = try request.fields.requiredText("principal")

        let workflow = try request.fields.requiredText("workflow")

        let allowed = await store.allows(principal: principal, workflow: workflow)

        return [
            "principal": .string(principal),
            "workflow": .string(workflow),
            "allowed": .bool(allowed)
        ]
    }

    // MARK: - Private
}
