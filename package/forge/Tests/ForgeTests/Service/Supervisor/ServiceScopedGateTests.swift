//
//  ServiceScopedGateTests.swift
//  ForgeTests
//
//  Created by JSilver on 8/8/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("ServiceScopedGate Tests")
struct ServiceScopedGateTests {
    private actor CollectingSink: EventSink {
        func emit(_ frame: JSONValue) async {}
    }
    
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("Acting as its own service is allowed")
    func actingAsAcceptsMatchingService() throws {
        // Given / When / Then
        try ServiceAuthorization.requireActingAs("slack", claims: TokenClaims(principal: "service:slack"), method: "m")
    }
    
    @Test("Acting as another service is rejected")
    func actingAsRejectsMismatchedService() throws {
        // Given / When / Then
        let error = try #require(throws: (any Error).self) {
            try ServiceAuthorization.requireActingAs(
                "slack", claims: TokenClaims(principal: "service:jira"), method: "m")
        }
        
        #expect(String(describing: error).contains("service:jira"), "denial reason should expose the principal: \(error)")
    }
    
    @Test("An operator can act as any service")
    func actingAsAllowsOperatorAnyService() throws {
        // Given / When / Then
        for principal in ["system:admin", "system:runner", "admin:jineun"] {
            try ServiceAuthorization.requireActingAs("slack", claims: TokenClaims(principal: principal), method: "m")
        }
    }
    
    @Test("Global control is not possible with a service token")
    func globalRejectsServiceToken() throws {
        // Given / When / Then
        let error = try #require(throws: (any Error).self) {
            try ServiceAuthorization.requireGlobal(
                claims: TokenClaims(principal: "service:jira"), method: "daemon.reload")
        }
        
        #expect(String(describing: error).contains("its own service alone"), "\(error)")
        try ServiceAuthorization.requireGlobal(claims: TokenClaims(principal: "system:admin"), method: "daemon.reload")
    }
    
    @Test("Cannot register with another service's token")
    func registerRejectsCrossServiceToken() async throws {
        // Given
        let authority = TokenAuthority()
        let bus = ServiceBus()
        let method = ServiceRegisterMethod(serviceBus: bus)
        let jira = authority.mint(TokenClaims(principal: "service:jira"))
        actor ErrorBox {
            var error: Error?
            
            func set(_ error: Error) { self.error = error }
        }
        
        let box = ErrorBox()
        
        // When
        let task = Task {
            do {
                try await method.handle(
                    RPCRequest(id: "r", method: "service.register",
                        params: ["token": .string(jira), "service": "slack"]), claims: try #require(authority.verify(jira)),
                    sink: CollectingSink())
            } catch { await box.set(error) }
        }
        
        var rejected = false
        for _ in 0..<100 {
            if await !bus.listing().isEmpty { break }
            if let error = await box.error {
                
                // Then
                #expect(String(describing: error).contains("service:jira"), "should be a service-scope denial: \(error)")
                rejected = true
                break
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        task.cancel()
        let listing = await bus.listing()
        #expect(rejected && listing.isEmpty, "slack registration with a service:jira token must be rejected before reaching the bus, listing=\(listing.map(\.0))")
    }
    
    @Test("Registration succeeds with its own service token")
    func registerAllowsOwnServiceToken() async throws {
        // Given
        let authority = TokenAuthority()
        let bus = ServiceBus()
        let method = ServiceRegisterMethod(serviceBus: bus)
        let slack = authority.mint(TokenClaims(principal: "service:slack"))
        
        // When
        let task = Task {
            try await method.handle(
                RPCRequest(id: "r", method: "service.register",
                    params: ["token": .string(slack), "service": "slack"]), claims: try #require(authority.verify(slack)),
                sink: CollectingSink())
        }
        
        var registered = false
        for _ in 0..<100 {
            if await !bus.listing().isEmpty {
                registered = true
                break
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        task.cancel()
        
        // Then
        #expect(registered, "registering under its own name should pass")
    }
    
    @Test("Cannot ack with another service's token")
    func ackRejectsCrossServiceToken() async throws {
        // Given
        let authority = TokenAuthority()
        let ack = ServiceAckMethod(serviceBus: ServiceBus())
        let jira = authority.mint(TokenClaims(principal: "service:jira"))
        
        // When
        do {
            _ = try await ack.handle(RPCRequest(
                id: "a", method: "service.ack",
                params: ["token": .string(jira), "service": "slack", "message_id": "m1", "result": [:]]), claims: try #require(authority.verify(jira)))
            
            // Then
            Issue.record("slack ack with a service:jira token must be rejected")
        } catch {
            #expect(String(describing: error).contains("service:jira"), "should be a service-scope denial: \(error)")
        }
    }
    
    @Test("Cannot shut down with another service's token")
    func shutdownRejectsCrossServiceToken() async throws {
        // Given
        let authority = TokenAuthority()
        let sup = ServiceSupervisor(services: [], directory: FileManager.default.temporaryDirectory,
            tokenAuthority: authority, lastRegistered: { _ in nil })
        let method = ServiceShutdownMethod(supervisor: sup)
        let jira = authority.mint(TokenClaims(principal: "service:jira"))
        
        // When
        do {
            _ = try await method.handle(RPCRequest(
                id: "s", method: "service.shutdown", params: ["token": .string(jira), "name": "slack"]), claims: try #require(authority.verify(jira)))
            
            // Then
            Issue.record("slack shutdown with a service:jira token must be rejected")
        } catch {
            #expect(String(describing: error).contains("service:jira"), "should be a service-scope denial: \(error)")
        }
    }
    
    @Test("Ack succeeds with its own service token")
    func ackAllowsOwnServiceToken() async throws {
        // Given
        let authority = TokenAuthority()
        let ack = ServiceAckMethod(serviceBus: ServiceBus())
        let slack = authority.mint(TokenClaims(principal: "service:slack"))
        
        // When
        let result = try await ack.handle(RPCRequest(
            id: "a", method: "service.ack",
            params: ["token": .string(slack), "service": "slack", "message_id": "m1", "result": [:]]), claims: try #require(authority.verify(slack)))
        
        // Then
        #expect(result["ok"]?.boolValue == true)
    }
    
    @Test("Denial wording comes from a single owner across all gates: it does not vary per gate")
    func policyDenialMessageIsUniformAcrossServiceGates() async throws {
        // Given
        let reader = try WorkflowReader(directory: nil)
        let bus = WorkflowEventBus()
        let authority = TokenAuthority()
        let runner = WorkflowRunner(
            workflows: reader,
            eventBus: bus,
            policyStore: PolicyStore(seed: ["system:other": ["*"]]),
            pool: WorkflowPool(maximumConcurrentSteps: Int.max, maximumActiveRuns: Int.max),
            workRegistry: WorkRegistry(),
            tokenAuthority: authority,
            capabilities: CapabilitySet(
                shell: ShellExecutor(),
                agent: AgentService(backend: StubBackend("noop")),
                resources: ResourceReader(workingDirectory: WorkingDirectory(directory: nil)),
                services: ServiceMessenger(serviceBus: ServiceBus(), workRegistry: WorkRegistry())
            ))
        let dispatchMethod = WorkflowDispatchMethod(runner: runner, workflows: reader,
            workRegistry: WorkRegistry())
        let streamMethod = WorkflowDispatchStreamMethod(dispatchMethod: dispatchMethod, eventBus: bus)
        let token = authority.mint(TokenClaims(principal: "system:rpc"))
        let spec: [String: JSONValue] = [
            "failing": ["nonzero_exit", "timeout"],
            "body": [["let": "x", "value": ["call": ["procedure": "shell", "arguments": ["command": ["/bin/echo", "n"]]]]]]
        ]
        var messages: [String] = []
        
        // When
        do {
            _ = try await dispatchMethod.handle(RPCRequest(
                id: "r-async", method: "workflow.dispatch",
                params: ["token": .string(token), "spec": .object(spec), "async": true]), claims: try #require(authority.verify(token)))
            
            // Then
            Issue.record("async gate should deny")
        } catch let denial as PolicyDenied { messages.append(denial.message) }
        do {
            try await streamMethod.handle(RPCRequest(
                id: "r-stream", method: "workflow.dispatch_stream",
                params: ["token": .string(token), "spec": .object(spec)]), claims: try #require(authority.verify(token)), sink: CollectingSink())
            Issue.record("stream gate should deny")
        } catch let denial as PolicyDenied { messages.append(denial.message) }
        #expect(messages.count == 2)
        #expect(Set(messages).count == 1, "per-gate wording must not diverge: \(messages)")
        #expect(!messages[0].contains("refused"), "the drifted '— refused' tail was removed during convergence")
    }
    
    // MARK: - Public
    // MARK: - Private
}
