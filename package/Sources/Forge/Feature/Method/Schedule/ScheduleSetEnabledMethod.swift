//
//  ScheduleSetEnabledMethod.swift
//  Forge
//
//  Created by JSilver on 8/9/26.
//

import Foundation

struct ScheduleSetEnabledMethod: Sendable {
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
        _ = try await workRegistry.requireLiveRecord(runID: claims.runID, context: "schedule.set_enabled")
        
        let id = try request.fields.requiredText("id")

        guard let enabled = try? request.fields.bool("enabled") else {
            throw ProtocolError("schedule.set_enabled: 'enabled' (bool) required")
        }

        let authorized = try await store.requireControl(
            of: id,
            claims: claims,
            policyStore: policyStore,
            workRegistry: workRegistry,
            context: "schedule.set_enabled"
        )

        try await store.setEnabled(
            id: authorized.id,
            enabled: enabled,
            authorizedWorkflow: authorized.workflow
        )

        return ["id": .string(authorized.id), "enabled": .bool(enabled)]
    }

    // MARK: - Private
}
