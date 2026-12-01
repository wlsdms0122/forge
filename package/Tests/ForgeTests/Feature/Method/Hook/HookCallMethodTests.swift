//
//  HookCallMethodTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/1/26.
//

import Foundation
import Testing
@testable import Forge

@Suite("HookCallMethod Tests")
struct HookCallMethodTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("a registered hook is answered with what the process's answer gives for the payload")
    func registeredHookIsAnswered() async throws {
        // Given
        let relay = BackendHookRelay()
        let hook = relay.register { payload in
            BackendHookReply(output: payload["tool_name"]?.stringValue ?? "", exitCode: 2)
        }
        let sut = HookCallMethod(relay: relay)

        // When
        let result = try await sut.handle(
            Self.request(["hook": .string(hook), "payload": ["tool_name": "Bash"]])
        )

        // Then
        #expect(result == ["output": "Bash", "exit_code": 2])
    }

    @Test("a hook whose process is over is refused")
    func removedHookIsRefused() async throws {
        // Given
        let relay = BackendHookRelay()
        let hook = relay.register { _ in BackendHookReply() }
        let sut = HookCallMethod(relay: relay)

        relay.remove(hook)

        // When, Then
        await #expect(throws: BackendHookUnknown.self) {
            try await sut.handle(Self.request(["hook": .string(hook), "payload": .null]))
        }
    }

    @Test("a call that names no hook is refused")
    func namelessCallIsRefused() async throws {
        // Given
        let sut = HookCallMethod(relay: BackendHookRelay())

        // When, Then
        await #expect(throws: ProtocolError.self) {
            try await sut.handle(Self.request(["payload": .null]))
        }
    }

    // MARK: - Private
    private static func request(_ params: [String: JSONValue]) -> RPCRequest {
        RPCRequest(id: "1", method: "hook.call", params: params)
    }
}
