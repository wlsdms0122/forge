//
//  ScheduleDeleteMethod.swift
//  Forge
//
//  Created by JSilver on 8/9/26.
//

import Foundation

struct ScheduleDeleteMethod: Sendable {
    // MARK: - Property
    let scheduler: WorkflowScheduler
    let policyStore: PolicyStore
    let workRegistry: WorkRegistry

    // MARK: - Initializer
    init(
        scheduler: WorkflowScheduler,
        policyStore: PolicyStore,
        workRegistry: WorkRegistry
    ) {
        self.scheduler = scheduler
        self.policyStore = policyStore
        self.workRegistry = workRegistry
    }

    // MARK: - Public
    func handle(_ request: RPCRequest, claims: TokenClaims) async throws -> JSONValue {
        _ = try await workRegistry.requireLiveRecord(runID: claims.runID, context: "schedule.delete")
        
        let id = try request.fields.requiredText("id")

        let authorized = try await scheduler.store.requireControl(
            of: id,
            claims: claims,
            policyStore: policyStore,
            workRegistry: workRegistry,
            context: "schedule.delete"
        )

        try await scheduler.delete(id: authorized.id, authorizedWorkflow: authorized.workflow)

        return ["id": .string(authorized.id), "deleted": true]
    }

    // MARK: - Private
}
