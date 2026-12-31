//
//  ScheduleUpdateMethod.swift
//  Forge
//
//  Created by JSilver on 12/31/26.
//

import Foundation

struct ScheduleUpdateMethod: Sendable {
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
        _ = try await workRegistry.requireLiveRecord(runID: claims.runID, context: "schedule.update")
        
        let id = try request.fields.requiredText("id")
        let authorized = try await scheduler.store.requireControl(
            of: id,
            claims: claims,
            policyStore: policyStore,
            workRegistry: workRegistry,
            context: "schedule.update"
        )
        
        guard request.fields["workflow"] == nil, request.fields["spec"] == nil else {
            throw ProtocolError(
                "schedule.update: what a schedule starts is not changed: make another for another 'workflow' or 'spec'"
            )
        }
        
        let now = Date()
        let fields = try ScheduleFields(reading: request.fields, now: now)
        
        guard !fields.isEmpty else {
            throw ProtocolError("schedule.update: nothing to change: give a trigger, 'inputs' or 'concurrency'")
        }
        
        return try await scheduler.update(
            id: authorized.id,
            with: fields,
            by: claims.principal,
            at: now,
            authorizedWorkflow: authorized.workflow
        ).answer()
    }
    
    // MARK: - Private
}
