//
//  ForgeEnvironment.swift
//  Forge
//
//  Created by JSilver on 8/9/26.
//

import Foundation
import Warp
import WarpStandard

struct ForgeEnvironment: ConcurrentEnvironment, StepSlotProviding {
    // MARK: - Property
    let capabilities: CapabilitySet
    let dispatcher: any RunDispatching
    let pool: WorkflowPool
    let runID: String
    let rootID: String
    let origin: DispatchOrigin

    // Every type the workflow is linked with, by which its values are written
    // as JSON.
    let types: [Name: TypeDeclaration]

    // Where the run's native verbs announce their steps.
    let bridge: EventBridge

    // MARK: - Initializer
    init(
        capabilities: CapabilitySet,
        dispatcher: any RunDispatching,
        pool: WorkflowPool,
        runID: String,
        rootID: String,
        origin: DispatchOrigin,
        types: [Name: TypeDeclaration],
        bridge: EventBridge
    ) {
        self.capabilities = capabilities
        self.dispatcher = dispatcher
        self.pool = pool
        self.runID = runID
        self.rootID = rootID
        self.origin = origin
        self.types = types
        self.bridge = bridge
    }

    // MARK: - Lifecycle
    // A piece of a fan-out speaks to no agent session it did not open.
    func isolateConcurrentWork<T: Sendable>(
        _ work: @Sendable () async throws -> T
    ) async throws -> T {
        try await AgentSession.apart(work)
    }

    // MARK: - Public
    static func from<P: NativeProcedure>(_ invocation: Invocation<P>) throws -> ForgeEnvironment {
        guard let environment = invocation.environment as? ForgeEnvironment else {
            throw RunRefused(
                "'\(invocation.selector)' needs the forge environment"
                    + " — run it through the forge executor"
            )
        }

        return environment
    }

    // The daemon's step-concurrency ceiling: resource-heavy actions (shell,
    // agent) hold a pool slot while they run — acquisition also marks
    // the run as running, which is what run-state observation reads.
    func acquireStepSlot() async throws {
        try await pool.acquireStepSlot(runID: runID)
    }

    func releaseStepSlot() async {
        await pool.releaseStepSlot(runID: runID)
    }

    // MARK: - Private
}
