//
//  ServiceRegisterMethodTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/24/26.
//

import Foundation
import Testing
@testable import Forge

@Suite("ServiceRegisterMethod Tests")
struct ServiceRegisterMethodTests {
    // MARK: - Property
    private let temporary = TemporaryDirectory("register")

    // MARK: - Initializer
    // MARK: - Test
    @Test("A registration that takes a name ends the connection that held it")
    func takingANameEndsTheConnectionThatHeldIt() async throws {
        // Given
        let authority = TokenAuthority()
        let router = try makeRouter(authority)
        let register = #"{"id":"r","method":"service.register","params":{"service":"svc","token":"\#(authority.mint(TokenClaims(principal: "system:admin")))"}}"#
        let first = ServedConnection(router: router)
        let second = ServedConnection(router: router)
        first.send(register)
        guard case .line = try await first.read() else {
            Issue.record("the first registration was not acknowledged")

            return
        }

        // When
        second.send(register)

        // Then
        guard case .line = try await second.read() else {
            Issue.record("the second registration was not acknowledged")

            return
        }
        #expect(try await first.read() == .ended)
        #expect(try await second.read(within: .milliseconds(200)) == .nothing)
    }

    // MARK: - Private
    private func makeRouter(_ authority: TokenAuthority) throws -> RPCRouter {
        let home = try temporary.make()
        let service = ServiceNamespace(
            supervisor: ServiceSupervisor(services: [], directory: home, tokenAuthority: authority),
            serviceBus: ServiceBus(),
            workRegistry: WorkRegistry(),
            configPath: nil,
            instanceHome: home,
            configSnapshot: ConfigSnapshot(ConfigReport(tomlPath: nil, entries: []))
        )

        return RPCRouter(methods: service.methods, authority: authority)
    }
}
