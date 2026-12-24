//
//  ScheduleDeleteMethod.swift
//  Forge
//
//  Created by JSilver on 8/9/26.
//

import Foundation

struct ScheduleDeleteMethod: Sendable {
    // MARK: - Property
    let store: ScheduleStore
    let policyStore: PolicyStore
    let workRegistry: WorkRegistry

    // MARK: - Initializer
    init(store: ScheduleStore, policyStore: PolicyStore, workRegistry: WorkRegistry) {
        self.store = store
        self.policyStore = policyStore
        self.workRegistry = workRegistry
    }

    // MARK: - Public
    func handle(_ request: RPCRequest, claims: TokenClaims) async throws -> JSONValue {
        guard let id = request.params["id"]?.stringValue, !id.isEmpty else {
            throw ProtocolError("schedule.delete: 'id' (string) required")
        }

        let authorized = try await store.requireControl(
            of: id,
            claims: claims,
            policyStore: policyStore,
            workRegistry: workRegistry,
            context: "schedule.delete"
        )

        try await store.delete(id: id, authorizedWorkflow: authorized.workflow)

        return ["id": .string(id), "deleted": true]
    }

    // MARK: - Private
}
