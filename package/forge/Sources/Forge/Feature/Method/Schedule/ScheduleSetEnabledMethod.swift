//
//  ScheduleSetEnabledMethod.swift
//  Forge
//
//  Created by JSilver on 8/9/26.
//

import Foundation

struct ScheduleSetEnabledMethod: Sendable {
    // MARK: - Property
    let scheduler: WorkflowScheduler
    let policyStore: PolicyStore
    let workRegistry: WorkRegistry

    // MARK: - Initializer
    init(scheduler: WorkflowScheduler, policyStore: PolicyStore, workRegistry: WorkRegistry) {
        self.scheduler = scheduler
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

        let authorized = try await scheduler.store.requireControl(
            of: id,
            claims: claims,
            policyStore: policyStore,
            workRegistry: workRegistry,
            context: "schedule.set_enabled"
        )
        
        // It fires without the policy being asked, so a grant that is taken back
        // later would not end what somebody else sets going here.
        guard !enabled || !authorized.isAdministrators || Principal.isAdministrator(claims.principal) else {
            throw PolicyDenied("schedule.set_enabled: '\(authorized.id)' is an admin's, and an admin alone enables it")
        }
        
        try await scheduler.setEnabled(
            id: authorized.id,
            enabled: enabled,
            authorizedWorkflow: authorized.workflow
        )

        return ["id": .string(authorized.id), "enabled": .bool(enabled)]
    }

    // MARK: - Private
}
