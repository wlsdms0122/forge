//
//  ScheduleControlGateTests.swift
//  ForgeTests
//
//  Created by JSilver on 8/8/26.
//

import Foundation
import Testing
@testable import Forge

@Suite("ScheduleControlGate Tests")
struct ScheduleControlGateTests {
    // MARK: - Property
    private let temporary = TemporaryDirectory("ctlgate")

    private let inlineSpec: [String: JSONValue] = [
        "failing": ["nonzero_exit", "timeout"],
            "body": [["let": "x", "value": ["call": ["procedure": "shell", "arguments": ["command": ["/bin/echo", "ok"]]]]]],
    ]
    
    // MARK: - Initializer
    // MARK: - Test
    @Test("Delete by an unauthorized principal is rejected")
    func deleteDeniedForUnauthorizedPrincipal() async throws {
        // Given
        let directory = try temporary.make("del-deny"); defer { try? FileManager.default.removeItem(at: directory) }
        let authority = TokenAuthority()
        let (store, id) = try await seedSchedule(directory, authority)
        let del = ScheduleDeleteMethod(
            store: store, ledger: FireLedger(path: directory.appendingPathComponent("ledger.json")), policyStore: PolicyStore(seed: ["cli:owner": ["<inline>"]]), workRegistry: WorkRegistry())
        let attacker = authority.mint(TokenClaims(principal: "cli:attacker"))
        do {
            _ = try await del.handle(RPCRequest(id: "d", method: "schedule.delete",
                    params: ["token": .string(attacker), "id": .string(id)]), claims: try #require(authority.verify(attacker)))

            // Then
            Issue.record("Delete by an out-of-scope principal should be rejected")
        } catch {
            #expect(String(describing: error).contains("not allowed"), "Should be a policy denial: \(error)")
        }

        let still = await store.snapshot().entries
        #expect(still.count == 1, "A rejected delete should leave the schedule in place")
    }
    
    @Test("An authorized principal can delete")
    func deleteAllowedForAuthorizedPrincipal() async throws {
        // Given
        let directory = try temporary.make("del-allow"); defer { try? FileManager.default.removeItem(at: directory) }
        let authority = TokenAuthority()
        let (store, id) = try await seedSchedule(directory, authority)
        let del = ScheduleDeleteMethod(
            store: store, ledger: FireLedger(path: directory.appendingPathComponent("ledger.json")), policyStore: PolicyStore(seed: ["cli:owner": ["<inline>"]]), workRegistry: WorkRegistry())
        let owner = authority.mint(TokenClaims(principal: "cli:owner"))
        let result = try await del.handle(RPCRequest(id: "d", method: "schedule.delete",
                params: ["token": .string(owner), "id": .string(id)]), claims: try #require(authority.verify(owner)))

        // Then
        #expect(result["deleted"]?.boolValue == true)
        let remaining = await store.snapshot().entries
        #expect(remaining.isEmpty, "A permitted delete should remove the schedule")
    }
    
    @Test("An unauthorized principal cannot toggle on/off either")
    func setEnabledDeniedForUnauthorizedPrincipal() async throws {
        // Given
        let directory = try temporary.make("toggle-deny"); defer { try? FileManager.default.removeItem(at: directory) }
        let authority = TokenAuthority()
        let (store, id) = try await seedSchedule(directory, authority)
        let toggle = ScheduleSetEnabledMethod(
            store: store, policyStore: PolicyStore(seed: ["cli:owner": ["<inline>"]]), workRegistry: WorkRegistry())
        let attacker = authority.mint(TokenClaims(principal: "cli:attacker"))
        do {
            _ = try await toggle.handle(RPCRequest(id: "t", method: "schedule.set_enabled",
                    params: ["token": .string(attacker), "id": .string(id), "enabled": false]), claims: try #require(authority.verify(attacker)))

            // Then
            Issue.record("Toggle by an out-of-scope principal should be rejected")
        } catch {
            #expect(String(describing: error).contains("not allowed"), "Should be a policy denial: \(error)")
        }
    }
    
    @Test("The token of a finished run creates, toggles and deletes no schedule")
    func finishedRunTokenControlsNothing() async throws {
        // Given
        let directory = try temporary.make("finished-run")
        let authority = TokenAuthority()
        let policyStore = PolicyStore(seed: ["cli:owner": ["<inline>"]])
        let (store, id) = try await seedSchedule(directory, authority)
        let claims = TokenClaims(principal: "cli:owner", runID: "wf-gone")
        let registry = WorkRegistry()
        let create = ScheduleCreateMethod(
            store: store, ledger: FireLedger(path: directory.appendingPathComponent("ledger.json")), workflows: try WorkflowReader(directory: nil), policyStore: policyStore, workRegistry: registry)
        let toggle = ScheduleSetEnabledMethod(store: store, policyStore: policyStore, workRegistry: registry)
        let delete = ScheduleDeleteMethod(store: store, ledger: FireLedger(path: directory.appendingPathComponent("ledger.json")), policyStore: policyStore, workRegistry: registry)

        // When
        await #expect(throws: TokenRejected.self) {
            try await create.handle(
                RPCRequest(id: "c", method: "schedule.create", params: ["spec": .object(inlineSpec), "after": "1s"]),
                claims: claims
            )
        }
        await #expect(throws: TokenRejected.self) {
            try await toggle.handle(
                RPCRequest(id: "t", method: "schedule.set_enabled", params: ["id": .string(id), "enabled": false]),
                claims: claims
            )
        }
        await #expect(throws: TokenRejected.self) {
            try await delete.handle(
                RPCRequest(id: "d", method: "schedule.delete", params: ["id": .string(id)]),
                claims: claims
            )
        }

        // Then
        let entries = await store.snapshot().entries
        #expect(entries.map(\.schedule.id) == [id])
        #expect(entries.first?.standing.isEnabled == true)
    }

    // MARK: - Private

    private func seedSchedule(_ directory: URL, _ authority: TokenAuthority) async throws -> (ScheduleStore, String) {
        let store = await ScheduleStore.started(directory: directory, standingFile: try temporary.file("standing.json"))
        let create = ScheduleCreateMethod(
            store: store, ledger: FireLedger(path: directory.appendingPathComponent("ledger.json")), workflows: try WorkflowReader(directory: nil),
            policyStore: PolicyStore(seed: ["cli:owner": ["<inline>"]]), workRegistry: WorkRegistry())
        let ownerToken = authority.mint(TokenClaims(principal: "cli:owner"))
        _ = try await create.handle(RPCRequest(
                id: "c", method: "schedule.create",
                params: ["token": .string(ownerToken), "spec": .object(inlineSpec), "after": "1h"]), claims: try #require(authority.verify(ownerToken)))
        let entries = await store.snapshot().entries
        let scheduleID = try #require(entries.first?.schedule.id)
        
        return (store, scheduleID)
    }
}
