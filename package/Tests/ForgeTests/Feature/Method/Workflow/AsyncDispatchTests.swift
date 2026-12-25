//
//  AsyncDispatchTests.swift
//  ForgeTests
//
//  Created by JSilver on 8/8/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("AsyncDispatch Tests")
struct AsyncDispatchTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("Policy denial throws immediately even for async dispatch")
    func asyncPolicyDenialThrowsSynchronously() async throws {
        // Given
        let (method, authority) = try makeDeniedMethod()
        let token = authority.mint(TokenClaims(principal: "system:rpc"))
        let specJSON: [String: JSONValue] = [
            "failing": ["nonzero_exit", "timeout"],
            "body": [["let": "x", "value": ["call": ["procedure": "shell", "arguments": ["command": ["/bin/echo", "nope"]]]]]]
        ]
        
        // When
        do {
            _ = try await method.handle(RPCRequest(
                id: "r-async-denied",
                method: "workflow.dispatch",
                params: ["token": .string(token), "spec": .object(specJSON), "async": true]
            ), claims: try #require(authority.verify(token)))
            
            // Then
            Issue.record("Policy denial should throw immediately even when async")
        } catch {
            #expect(String(describing: error).contains("not allowed"), "Rejection reason should be a policy denial: \(error)")
        }
    }
    
    @Test("Sync dispatch returns the completed result")
    func syncReturnsCompletedResult() async throws {
        // Given
        let (method, authority) = try makeMethod()
        let token = authority.mint(TokenClaims(principal: "system:rpc"))
        let specJSON: [String: JSONValue] = [
            "failing": ["nonzero_exit", "timeout"],
            "body": [
                ["let": "x", "value": ["call": ["procedure": "shell", "arguments": ["command": ["/bin/echo", "done"]]]]]
            ],
            "returns": "Dictionary<String, Any>",
            "result": ["dictionary": [["v", ["ref": "x"]]]]
        ]
        
        // When
        let result = try await method.handle(RPCRequest(
            id: "r-sync",
            method: "workflow.dispatch",
            params: ["token": .string(token), "spec": .object(specJSON), "async": false]
        ), claims: try #require(authority.verify(token)))
        
        // Then
        #expect(result["status"]?.stringValue == "ok")
        let output = result["output"]?.objectValue
        #expect(output?["v"] != nil)
    }
    
    @Test("A run that returned null answers an output of null")
    func nullReturnAnswersNullOutput() async throws {
        // Given
        let (method, authority) = try makeMethod()
        let token = authority.mint(TokenClaims(principal: "system:rpc"))
        let specJSON: [String: JSONValue] = ["returns": "String?", "result": .null]
        
        // When
        let result = try await method.handle(RPCRequest(
            id: "r-null",
            method: "workflow.dispatch",
            params: ["token": .string(token), "spec": .object(specJSON)]
        ), claims: try #require(authority.verify(token)))
        
        // Then
        #expect(result["status"]?.stringValue == "ok")
        #expect(result["output"] == .null)
    }
    
    @Test("A failed run answers its error and no output, since it returned nothing")
    func failedRunAnswersNoOutput() async throws {
        // Given
        let (method, authority) = try makeMethod()
        let token = authority.mint(TokenClaims(principal: "system:rpc"))
        let specJSON: [String: JSONValue] = [
            "failing": ["nonzero_exit", "timeout"],
            "body": [["let": "boom", "value": ["call": ["procedure": "shell", "arguments": ["command": ["/usr/bin/false"]]]]]]
        ]
        
        // When
        let result = try await method.handle(RPCRequest(
            id: "r-failed",
            method: "workflow.dispatch",
            params: ["token": .string(token), "spec": .object(specJSON)]
        ), claims: try #require(authority.verify(token)))
        
        // Then
        #expect(result["status"]?.stringValue == "failed")
        #expect(result["error"] != nil)
        #expect(result["output"] == nil)
    }
    
    @Test("Async dispatch returns immediately with running status")
    func asyncReturnsImmediatelyWithRunningStatus() async throws {
        // Given
        let (method, authority) = try makeMethod()
        let token = authority.mint(TokenClaims(principal: "system:rpc"))
        let specJSON: [String: JSONValue] = [
            "failing": ["nonzero_exit", "timeout"],
            "body": [
                ["let": "slow", "value": ["call": ["procedure": "shell", "arguments": ["command": ["/bin/sleep", "30"]]]]]
            ]
        ]
        
        // When
        let startedAt = ContinuousClock.now
        let result = try await method.handle(RPCRequest(
            id: "r-async",
            method: "workflow.dispatch",
            params: ["token": .string(token), "spec": .object(specJSON), "async": true]
        ), claims: try #require(authority.verify(token)))
        let elapsed = ContinuousClock.now - startedAt
        
        // Then
        #expect(elapsed < .seconds(15), "async=true should return before the workflow completes")
        #expect(result["status"]?.stringValue == "running")
        let runID = try #require(result["run_id"]?.stringValue)
        #expect(runID.hasPrefix("wf-"), "runID should be forge-minted (wf-*): \(runID)")
        #expect(runID != "r-async")
        #expect(await method.runner.pool.cancel(runID: runID))
    }
    
    @Test("A run an async dispatch answered with can be cancelled at once")
    func asyncRunCanBeCancelledAtOnce() async throws {
        // Given
        let (sut, _) = try makeMethod()
        
        for _ in 0..<20 {
            // When
            let result = try await sut.handle(Self.sleepingRequest(), claims: TokenClaims(principal: "system:rpc"))
            let runID = try #require(result["run_id"]?.stringValue)
            
            // Then
            #expect(await sut.runner.pool.cancel(runID: runID), "the run was not in the pool as its id was answered")
        }
    }
    
    @Test("An async dispatch the run cap refuses fails at once")
    func asyncRunCapRefusalThrows() async throws {
        // Given
        let (sut, _) = try makeMethod(policy: ["*": ["*"]], maximumActiveRuns: 1)
        try await sut.runner.pool.register(
            runID: "wf-first",
            workflowName: "first.yaml",
            rootID: "wf-first",
            origin: .manual,
            principal: "system:rpc"
        )
        
        // When / Then
        await #expect(throws: RunCapExceeded.self) {
            _ = try await sut.handle(Self.sleepingRequest(), claims: TokenClaims(principal: "system:rpc"))
        }
        #expect(await sut.runner.pool.snapshot().map(\.runID) == ["wf-first"])
    }
    
    // MARK: - Public
    // MARK: - Private
    private static func sleepingRequest() -> RPCRequest {
        RPCRequest(
            id: "r-async",
            method: "workflow.dispatch",
            params: [
                "spec": [
                    "failing": ["nonzero_exit", "timeout"],
                    "body": [
                        ["let": "slow", "value": ["call": ["procedure": "shell", "arguments": ["command": ["/bin/sleep", "5"]]]]]
                    ]
                ],
                "async": true
            ]
        )
    }
    
    private func makeMethod() throws -> (WorkflowDispatchMethod, TokenAuthority) {
        try makeMethod(policy: ["*": ["*"]])
    }
    
    private func makeDeniedMethod() throws -> (WorkflowDispatchMethod, TokenAuthority) {
        try makeMethod(policy: ["system:other": ["*"]])
    }
    
    private func makeMethod(
        policy: [String: [String]],
        maximumActiveRuns: Int = Int.max
    ) throws -> (WorkflowDispatchMethod, TokenAuthority) {
        let reader = try WorkflowReader(directory: nil)
        let bus = WorkflowEventBus()
        let authority = TokenAuthority()
        let runner = WorkflowRunner(workflows: reader,
            eventBus: bus,
            policyStore: PolicyStore(seed: policy),
            pool: WorkflowPool(maximumConcurrentSteps: Int.max, maximumActiveRuns: maximumActiveRuns),
            workRegistry: WorkRegistry(),
            tokenAuthority: authority,
            capabilities: CapabilitySet(
                shell: ShellExecutor(),
                agent: AgentService(backend: StubBackend("noop")),
                resources: ResourceReader(workingDirectory: WorkingDirectory(directory: nil)),
                services: ServiceMessenger(serviceBus: ServiceBus(), workRegistry: WorkRegistry())
            ))
        let method = WorkflowDispatchMethod(runner: runner, workflows: reader,
            workRegistry: WorkRegistry())
        
        return (method, authority)
    }
}

