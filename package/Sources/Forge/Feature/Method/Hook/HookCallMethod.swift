//
//  HookCallMethod.swift
//  Forge
//
//  Created by JSilver on 12/1/26.
//

import Foundation

// A backend's hook process asking what answers it.
struct HookCallMethod: Sendable {
    // MARK: - Property
    let relay: BackendHookRelay

    // MARK: - Initializer
    init(relay: BackendHookRelay) {
        self.relay = relay
    }

    // MARK: - Public
    func handle(_ request: RPCRequest) async throws -> JSONValue {
        let hook = try request.fields.requiredText("hook")

        let reply = try await relay.call(hook, payload: request.fields["payload"] ?? .null)

        return ["output": .string(reply.output), "exit_code": .int(Int(reply.exitCode))]
    }

    // MARK: - Private
}
