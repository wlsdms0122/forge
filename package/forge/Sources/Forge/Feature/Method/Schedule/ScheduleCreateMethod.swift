//
//  ScheduleCreateMethod.swift
//  Forge
//
//  Created by JSilver on 8/9/26.
//

import Foundation

struct ScheduleCreateMethod: Sendable {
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
        _ = try await workRegistry.requireLiveRecord(runID: claims.runID, context: "schedule.create")
        
        let (workflowName, specJSON) = try await Self.resolveDispatchTarget(
            fields: request.fields,
            context: "schedule.create",
            workflows: scheduler.workflows
        )

        try await DispatchAuthorization.requireDispatch(
            claims: claims,
            workflow: workflowName,
            policyStore: policyStore,
            workRegistry: workRegistry,
            context: "schedule.create"
        )

        let now = Date()
        let fields = try ScheduleFields(reading: request.fields, now: now)
        
        guard let trigger = fields.trigger else {
            throw ProtocolError("schedule.create: one of 'every', 'at', 'once' or 'after' is required")
        }

        let scheduleID: String

        if let given = try request.fields.text("id") {
            scheduleID = given
        } else {
            scheduleID = "s-\(Int(Date().timeIntervalSince1970))-"
                + UUID().uuidString.prefix(6).lowercased()
        }

        let requested = Schedule(
            id: scheduleID,
            workflow: workflowName,
            trigger: trigger,
            concurrency: fields.concurrency ?? .queue,
            inputs: fields.inputs,
            spec: specJSON,
            maker: claims.principal
        )
        
        try await scheduler.create(requested, at: now)

        return try requested.answer()
    }

    // MARK: - Private
    private static func resolveDispatchTarget(
        fields: RPCObject,
        context: String,
        workflows: WorkflowReader
    ) async throws -> (name: String, spec: [String: JSONValue]?) {
        let nameParam = try fields.text("workflow")
        let specParam = try fields.object("spec")

        switch (nameParam, specParam) {
        case let (name?, nil):
            _ = try await workflows.workflow(at: name)

            return (name, nil)

        case let (nil, spec?):
            _ = try await workflows.inline(spec)

            return (Workflow.inlineSigil, spec)

        case (.some, .some):
            throw ProtocolError(
                "\(context): 'workflow' and 'spec' are mutually exclusive; pass only one")

        case (nil, nil):
            throw ProtocolError(
                "\(context): one of 'workflow' (its path) or 'spec' (inline workflow JSON) is required")
        }
    }
}
