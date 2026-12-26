//
//  SendAction.swift
//  Forge
//
//  Created by JSilver on 12/24/26.
//

import Foundation
import Warp

// Hands a payload to a registered service and waits for its answer. The work
// is the service's, so the step takes no step slot.
struct SendAction: ForgeAction {
    enum Parameters: Int, ParameterSet {
        case service
        case payload
        case timeout

        // MARK: - Property
        var declared: Parameter {
            switch self {
            case .service:
                Parameter(name: "service", type: .string)

            case .payload:
                Parameter(name: "payload", type: .dictionary(key: .string, value: .any))

            case .timeout:
                Parameter(name: "timeout", type: .optional(.double))
            }
        }

        // MARK: - Initializer
        // MARK: - Public
        // MARK: - Private
    }

    // MARK: - Property
    static let signature = Signature(
        of: Self.self,
        returns: .any,
        failing: .these([ServiceFailed.type, ServiceUnavailable.type, DeadlineExceeded.type]),
        isolation: .isolated
    )

    // MARK: - Initializer
    // MARK: - Public
    func act(_ invocation: Invocation<Self>, in environment: ForgeEnvironment) async throws -> Warp.Value {
        let service = ValueBridge.text(invocation[.service])
        let payload = try ValueBridge.fields(invocation[.payload]).mapValues { field in
            try ValueBridge.json(field, in: environment.types)
        }

        return try await Deadline(seconds: ValueBridge.number(invocation[.timeout])).run {
            try ValueBridge.value(
                await environment.capabilities.services.send(payload, to: service, runID: environment.runID)
            )
        }
    }

    // MARK: - Private
}
