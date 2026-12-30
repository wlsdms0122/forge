//
//  ScheduleNamespace.swift
//  Forge
//
//  Created by JSilver on 10/25/26.
//

import Foundation

// The `schedule.*` methods and what each caller presents.
struct ScheduleNamespace: Sendable {
    // MARK: - Property
    let methods: [RPCMethod]

    // MARK: - Initializer
    init(
        scheduler: WorkflowScheduler,
        policyStore: PolicyStore,
        workRegistry: WorkRegistry
    ) {
        let list = ScheduleListMethod(store: scheduler.store, ledger: scheduler.ledger)
        let setEnabled = ScheduleSetEnabledMethod(
            scheduler: scheduler,
            policyStore: policyStore,
            workRegistry: workRegistry
        )
        let create = ScheduleCreateMethod(
            scheduler: scheduler,
            policyStore: policyStore,
            workRegistry: workRegistry
        )
        let update = ScheduleUpdateMethod(
            scheduler: scheduler,
            policyStore: policyStore,
            workRegistry: workRegistry
        )
        let delete = ScheduleDeleteMethod(
            scheduler: scheduler,
            policyStore: policyStore,
            workRegistry: workRegistry
        )

        self.methods = [
            RPCMethod("schedule.list", .unary(.token) { request, _ in
                try await list.handle(request)
            }),
            RPCMethod("schedule.set_enabled", .unary(.token) { request, claims in
                try await setEnabled.handle(request, claims: claims)
            }),
            RPCMethod("schedule.create", .unary(.token) { request, claims in
                try await create.handle(request, claims: claims)
            }),
            RPCMethod("schedule.update", .unary(.token) { request, claims in
                try await update.handle(request, claims: claims)
            }),
            RPCMethod("schedule.delete", .unary(.token) { request, claims in
                try await delete.handle(request, claims: claims)
            })
        ]
    }

    // MARK: - Public
    // MARK: - Private
}
