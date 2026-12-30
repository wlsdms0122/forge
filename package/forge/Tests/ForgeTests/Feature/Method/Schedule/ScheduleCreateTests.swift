//
//  ScheduleCreateTests.swift
//  ForgeTests
//
//  Created by JSilver on 10/26/26.
//

import Foundation
import Testing
@testable import Forge

@Suite("ScheduleCreate Tests")
struct ScheduleCreateTests {
    // MARK: - Property
    private let temporary = TemporaryDirectory("schedulecreate")

    // MARK: - Initializer
    // MARK: - Test
    @Test("A refused inline spec gives the refusal's message as its reason")
    func refusedSpecGivesTheRefusalMessage() async throws {
        // Given
        let directory = try temporary.make("refused")
        defer { try? FileManager.default.removeItem(at: directory) }
        let authority = TokenAuthority()
        let reader = try WorkflowReader(directory: nil)
        let method = ScheduleCreateMethod(
            store: await ScheduleStore.started(directory: directory, standingFile: directory.appendingPathComponent("standing.json")), ledger: FireLedger(path: directory.appendingPathComponent("ledger.json")),
            workflows: reader,
            policyStore: PolicyStore(seed: ["cli:response": ["<inline>"]]), workRegistry: WorkRegistry())
        let token = authority.mint(TokenClaims(principal: "cli:response"))
        let badSpec: [String: JSONValue] = [
            "body": [["let": "x", "value": ["format": 5]]],
        ]
        let refusal = await #expect(throws: WorkflowValidationError.self) {
            try await reader.inline(badSpec)
        }

        // When
        let error = await #expect(throws: WorkflowValidationError.self) {
            try await method.handle(RPCRequest(
                    id: "q1", method: "schedule.create",
                    params: ["token": .string(token), "spec": .object(badSpec), "after": "1h"]), claims: try #require(authority.verify(token)))
        }

        // Then
        #expect(try error?.message == #require(refusal).message)
    }

    // MARK: - Public
    // MARK: - Private
}
