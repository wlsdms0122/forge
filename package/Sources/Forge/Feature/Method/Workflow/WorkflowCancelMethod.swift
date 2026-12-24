//
//  WorkflowCancelMethod.swift
//  Forge
//
//  Created by JSilver on 8/9/26.
//

import Foundation

struct WorkflowCancelMethod: Sendable {
    // MARK: - Property
    let pool: WorkflowPool
    let policyStore: PolicyStore
    let workRegistry: WorkRegistry

    // MARK: - Initializer
    init(pool: WorkflowPool, policyStore: PolicyStore, workRegistry: WorkRegistry) {
        self.pool = pool
        self.policyStore = policyStore
        self.workRegistry = workRegistry
    }

    // MARK: - Public
    func handle(_ request: RPCRequest, claims: TokenClaims) async throws -> JSONValue {
        guard let id = request.params["run_id"]?.stringValue, !id.isEmpty else {
            throw ProtocolError("workflow.cancel: 'run_id' (string) required")
        }

        try await DispatchAuthorization.requireRunControl(
            claims: claims,
            runID: id,
            pool: pool,
            policyStore: policyStore,
            workRegistry: workRegistry,
            context: "workflow.cancel"
        )

        let cancelled = await pool.cancel(runID: id)

        return ["cancelled": .bool(cancelled), "run_id": .string(id)]
    }

    // MARK: - Private
}
