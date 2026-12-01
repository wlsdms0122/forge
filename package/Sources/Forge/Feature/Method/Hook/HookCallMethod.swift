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
        guard let hook = request.params["hook"]?.stringValue, !hook.isEmpty else {
            throw ProtocolError("hook.call: 'hook' (string) required")
        }

        let reply = try await relay.call(hook, payload: request.params["payload"] ?? .null)

        return ["output": .string(reply.output), "exit_code": .int(Int(reply.exitCode))]
    }

    // MARK: - Private
}
