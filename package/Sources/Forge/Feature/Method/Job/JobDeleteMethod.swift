//
//  JobDeleteMethod.swift
//  Forge
//
//  Created by JSilver on 8/9/26.
//

import Foundation

struct JobDeleteMethod: Sendable {
    // MARK: - Property
    let store: JobStore

    // MARK: - Initializer
    init(store: JobStore) {
        self.store = store
    }

    // MARK: - Public
    func handle(_ request: RPCRequest, claims: TokenClaims) async throws -> JSONValue {
        let id = try request.fields.requiredText("id")

        let job = try await store.requireJob(id)

        try await store.delete(id: job.id, by: claims.id)

        return ["id": .string(job.id), "deleted": true]
    }

    // MARK: - Private
}
