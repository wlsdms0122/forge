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
    let ledger: FireLedger
    let policyStore: PolicyStore
    let workRegistry: WorkRegistry

    // MARK: - Initializer
    init(
        store: ScheduleStore,
        ledger: FireLedger,
        policyStore: PolicyStore,
        workRegistry: WorkRegistry
    ) {
        self.store = store
        self.ledger = ledger
        self.policyStore = policyStore
        self.workRegistry = workRegistry
    }

    // MARK: - Public
    func handle(_ request: RPCRequest, claims: TokenClaims) async throws -> JSONValue {
        _ = try await workRegistry.requireLiveRecord(runID: claims.runID, context: "schedule.delete")
        
        let id = try request.fields.requiredText("id")

        let authorized = try await store.requireControl(
            of: id,
            claims: claims,
            policyStore: policyStore,
            workRegistry: workRegistry,
            context: "schedule.delete"
        )

        try await store.delete(id: authorized.id, authorizedWorkflow: authorized.workflow)
        try await ledger.clear(id: authorized.id)

        return ["id": .string(authorized.id), "deleted": true]
    }

    // MARK: - Private
}
