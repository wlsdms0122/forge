//
//  ServerTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/24/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("Server Tests")
struct ServerTests {
    private struct DiscardingSink: EventSink {
        func emit(_ frame: JSONValue) async {}
    }
    
    // MARK: - Property
    /// The Auth column of document/API.md, section 4.
    private static let access: [String: String] = [
        "workflow.dispatch": "token",
        "workflow.dispatch_stream": "token",
        "workflow.describe": "token",
        "workflow.list_active": "token",
        "workflow.watch": "token",
        "workflow.health": "token",
        "workflow.cancel": "token",
        "schedule.list": "token",
        "schedule.set_enabled": "token",
        "schedule.create": "token",
        "schedule.delete": "token",
        "job.create": "token",
        "job.show": "token",
        "job.list": "token",
        "job.update": "token",
        "job.delete": "token",
        "session.list": "token",
        "session.show": "token",
        "session.delete": "token",
        "session.hold": "token",
        "resource.list": "token",
        "resource.read": "token",
        "policy.list": "token",
        "policy.check": "token",
        "token.issue": "token",
        "hook.call": "token",
        "daemon.status": "none",
        "daemon.reload": "operator",
        "service.send": "token",
        "service.list": "token",
        "service.register": "operator",
        "service.ack": "operator",
        "service.run": "operator",
        "service.shutdown": "operator",
        "service.restart": "operator",
        "service.status": "token"
    ]
    
    private let temporary = TemporaryDirectory("server")
    
    // MARK: - Initializer
    // MARK: - Test
    @Test("Every method the daemon answers asks its caller for what the API table says")
    func methodsAskForTheirAccess() async throws {
        // Given
        let sut = try makeServer()
        
        // When
        let methods = await sut.router.methods
        
        // Then
        #expect(methods.mapValues(Self.access) == Self.access)
    }
    
    @Test(
        "A run's token is refused by every operator method",
        arguments: access.filter { row in row.value == "operator" }.keys.sorted()
    )
    func operatorMethodRefusesARunToken(method: String) async throws {
        // Given
        let sut = try makeServer()
        let token = await sut.tokenAuthority.mint(TokenClaims(principal: "cli:bot/response.yaml", runID: "wf-1"))
        let request = RPCRequest(
            id: "1",
            method: method,
            params: ["token": .string(token), "service": "slack", "name": "slack", "message_id": "m-1"]
        )
        let router = await sut.router
        
        // When
        let refusal = await #expect(throws: ProtocolError.self) {
            if let stream = router.streamingHandler(for: method) {
                try await stream(request, DiscardingSink())
            } else {
                _ = try await router.dispatch(request)
            }
        }
        
        // Then
        #expect(refusal?.message.contains("operator action") == true, "\(refusal?.message ?? "")")
    }
    
    @Test("A reload over the router is what the daemon's status prints from then on")
    func reloadIsSeenInStatus() async throws {
        // Given
        let sut = try makeServer()
        let token = await sut.tokenAuthority.mint(TokenClaims(principal: "system:admin"))
        let router = await sut.router
        
        try "[session]\ncontext_limit = 7000\n".write(
            to: await sut.instanceHome.appendingPathComponent("config.toml"),
            atomically: true,
            encoding: .utf8
        )
        
        // When
        _ = try await router.dispatch(RPCRequest(id: "1", method: "daemon.reload", params: ["token": .string(token)]))
        
        // Then
        let status = try await router.dispatch(RPCRequest(id: "2", method: "daemon.status", params: [:]))
        let limit = status["config"]?["values"]?.arrayValue?
            .first { value in value["key"] == "session.context_limit" }
        
        #expect(limit?["value"] == "7000")
        #expect(limit?["source"] == "toml")
    }
    
    @Test("A reload over the router starts the step a raised cap has room for, and the pool answers with the new caps")
    func reloadResizesThePool() async throws {
        // Given
        let sut = try makeServer(pool: ForgeConfig.PoolConfig(maximumConcurrentSteps: 1, maximumActiveRuns: 2))
        let token = await sut.tokenAuthority.mint(TokenClaims(principal: "system:admin"))
        let router = await sut.router
        let pool = await sut.workflowPool
        let ask = { (method: String) in
            try await router.dispatch(RPCRequest(id: "1", method: method, params: ["token": .string(token)]))
        }
        
        for run in ["holder", "waiter"] {
            try await pool.register(runID: run, workflowName: "wf", rootID: run, origin: .manual, principal: "t")
        }
        
        try await pool.acquireStepSlot(runID: "holder")
        
        Task { try await pool.acquireStepSlot(runID: "waiter") }
        
        while await pool.queuedWaiters == 0 { await Task.yield() }
        
        try "[pool]\nmaximum_concurrent_steps = 2\nmaximum_active_runs = 4\n".write(
            to: await sut.instanceHome.appendingPathComponent("config.toml"),
            atomically: true,
            encoding: .utf8
        )
        
        // When
        _ = try await ask("daemon.reload")
        
        // Then
        let active = try await ask("workflow.list_active")
        let health = try await ask("workflow.health")
        
        #expect(active["maximum_concurrent_steps"] == 2)
        #expect(active["free_slots"] == 0)
        #expect(active["queued_waiters"] == 0)
        #expect(health["slots"]?["max"] == 2)
        #expect(health["runs"]?["cap"] == 4)
    }
    
    // MARK: - Public
    // MARK: - Private
    private static func access(_ method: RPCMethod) -> String {
        switch method.handler {
        case .open:
            return "none"
        
        case .unary(.token, _), .streaming(.token, _):
            return "token"
        
        case .unary(.operator, _), .streaming(.operator, _):
            return "operator"
        }
    }
    
    private func makeServer(pool: ForgeConfig.PoolConfig = ForgeConfig.PoolConfig()) throws -> Server {
        let home = try temporary.make()
        
        return try Server(
            config: ForgeConfig(
                stateDirectory: home.appendingPathComponent("state"),
                logJSONL: home.appendingPathComponent("forge.log.jsonl"),
                errorLog: home.appendingPathComponent("error.log"),
                pool: pool
            ),
            configReport: ConfigReport(tomlPath: nil, entries: []),
            instanceHome: home,
            instance: "test",
            vocabulary: ForgeVocabulary.shipped.get()
        )
    }
}
