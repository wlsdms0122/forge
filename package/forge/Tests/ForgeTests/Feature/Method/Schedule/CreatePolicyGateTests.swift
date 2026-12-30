//
//  CreatePolicyGateTests.swift
//  ForgeTests
//
//  Created by JSilver on 8/8/26.
//

import Foundation
import Testing
@testable import Forge

@Suite("CreatePolicyGate Tests")
struct CreatePolicyGateTests {
    // MARK: - Property
    private let temporary = TemporaryDirectory("creategate")

    private let inlineSpec: [String: JSONValue] = [
        "failing": ["nonzero_exit", "timeout"],
            "body": [["let": "x", "value": ["call": ["procedure": "shell", "arguments": ["command": ["/bin/echo", "ok"]]]]]],
    ]
    
    // MARK: - Initializer
    // MARK: - Test
    // MARK: - schedule.create (one-shot: after)
    @Test("One-shot create passes when policy allows it")
    func oneShotCreateAllowedByPolicy() async throws {
        // Given
        let directory = try temporary.make("once-allow")
        defer { try? FileManager.default.removeItem(at: directory) }
        let authority = TokenAuthority()
        let method = ScheduleCreateMethod(
            store: await ScheduleStore.started(directory: directory, standingFile: try temporary.file("standing.json")), ledger: FireLedger(path: directory.appendingPathComponent("ledger.json")),
            workflows: try WorkflowReader(directory: nil),
            policyStore: PolicyStore(seed: ["cli:response": ["<inline>"]]), workRegistry: WorkRegistry())
        let token = authority.mint(TokenClaims(principal: "cli:response"))
        let result = try await method.handle(RPCRequest(
                id: "q1", method: "schedule.create",
                params: ["token": .string(token), "spec": .object(inlineSpec), "after": "1h"]), claims: try #require(authority.verify(token)))

        // Then
        #expect(result["workflow"]?.stringValue == "<inline>")
    }
    
    @Test("One-shot create is rejected when policy blocks it")
    func oneShotCreateDeniedByPolicy() async throws {
        // Given
        let directory = try temporary.make("once-deny")
        defer { try? FileManager.default.removeItem(at: directory) }
        let authority = TokenAuthority()
        let store = await ScheduleStore.started(directory: directory, standingFile: try temporary.file("standing.json"))
        let method = ScheduleCreateMethod(
            store: store, ledger: FireLedger(path: directory.appendingPathComponent("ledger.json")),
            workflows: try WorkflowReader(directory: nil),
            policyStore: PolicyStore(seed: ["cli:response": ["worker"]]), workRegistry: WorkRegistry())
        let token = authority.mint(TokenClaims(principal: "cli:<inline>"))
        do {
            _ = try await method.handle(RPCRequest(
                    id: "q2", method: "schedule.create",
                    params: ["token": .string(token), "spec": .object(inlineSpec), "after": "1h"]), claims: try #require(authority.verify(token)))

            // Then
            Issue.record("Registration by a principal absent from the policy should be rejected")
        } catch {
            #expect(String(describing: error).contains("not allowed"), "Rejection reason should be a policy denial: \(error)")
        }

        let entries = await store.snapshot().entries
        #expect(entries.isEmpty, "A rejected registration should leave no file behind")
    }

    // MARK: - schedule.create (recurring: every)
    @Test("Schedule create is rejected when policy blocks it")
    func scheduleCreateDeniedByPolicy() async throws {
        // Given
        let directory = try temporary.make("sched-deny")
        defer { try? FileManager.default.removeItem(at: directory) }
        let authority = TokenAuthority()
        let store = await ScheduleStore.started(directory: directory, standingFile: try temporary.file("standing.json"))
        let method = ScheduleCreateMethod(
            store: store, ledger: FireLedger(path: directory.appendingPathComponent("ledger.json")),
            workflows: try WorkflowReader(directory: nil),
            policyStore: PolicyStore(seed: ["system:*": ["*"]]), workRegistry: WorkRegistry())
        let token = authority.mint(TokenClaims(principal: "cli:response"))
        do {
            _ = try await method.handle(RPCRequest(
                    id: "q3", method: "schedule.create",
                    params: ["token": .string(token), "spec": .object(inlineSpec), "every": "1h"]), claims: try #require(authority.verify(token)))

            // Then
            Issue.record("Registration by a principal absent from the policy should be rejected")
        } catch {
            #expect(String(describing: error).contains("not allowed"), "Rejection reason should be a policy denial: \(error)")
        }

        let entries = await store.snapshot().entries
        #expect(entries.isEmpty, "A rejected registration should leave no file behind")
    }

    @Test("Schedule create passes when policy allows it")
    func scheduleCreateAllowedByPolicy() async throws {
        // Given
        let directory = try temporary.make("sched-allow")
        defer { try? FileManager.default.removeItem(at: directory) }
        let authority = TokenAuthority()
        let method = ScheduleCreateMethod(
            store: await ScheduleStore.started(directory: directory, standingFile: try temporary.file("standing.json")), ledger: FireLedger(path: directory.appendingPathComponent("ledger.json")),
            workflows: try WorkflowReader(directory: nil),
            policyStore: PolicyStore(seed: ["cli:*": ["<inline>"]]), workRegistry: WorkRegistry())
        let token = authority.mint(TokenClaims(principal: "cli:response"))
        let result = try await method.handle(RPCRequest(
                id: "q4", method: "schedule.create",
                params: ["token": .string(token), "spec": .object(inlineSpec), "every": "1h"]), claims: try #require(authority.verify(token)))

        // Then
        #expect(result["workflow"]?.stringValue == "<inline>")
    }
    
    // MARK: - Private
}
