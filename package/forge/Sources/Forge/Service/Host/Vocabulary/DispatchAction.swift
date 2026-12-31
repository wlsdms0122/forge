//
//  DispatchAction.swift
//  Forge
//
//  Created by JSilver on 8/9/26.
//

import Foundation
import Warp

// Asks the daemon for an isolated run of a workflow: its own lifetime,
// policy check and slot, where a `call` stays inside this run. The daemon
// settles the inputs against the target's signature.
struct DispatchAction: ForgeAction {
    enum Parameters: Int, ParameterSet {
        case path
        case inputs
        case timeout

        // MARK: - Property
        var declared: Parameter {
            switch self {
            case .path:
                Parameter(name: "path", type: .string)

            case .inputs:
                Parameter(name: "inputs", type: .dictionary(key: .string, value: .any))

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
        failing: .these([ChildRunFailed.type, DeadlineExceeded.type]),
        isolation: .isolated
    )

    // MARK: - Initializer
    // MARK: - Public
    func act(_ invocation: Invocation<Self>, in environment: ForgeEnvironment) async throws -> Warp.Value {
        let path = environment.naming(ValueBridge.text(invocation[.path]))
        let inputs = try ValueBridge.fields(invocation[.inputs])

        return try await Deadline(seconds: ValueBridge.number(invocation[.timeout])).run {
            try await environment.dispatcher.dispatch(path: path, inputs: inputs)
        }
    }

    // MARK: - Private
}
