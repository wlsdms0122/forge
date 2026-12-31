//
//  RunIdentityTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/26/26.
//

@testable import Forge
import Foundation
import Testing
import Warp

/// Who a run acts as. Each test reads the token a subprocess of the run holds.
@Suite("Run Identity Tests")
struct RunIdentityTests {
    private struct Harness {
        // MARK: - Property
        let runner: WorkflowRunner
        let reader: WorkflowReader
        let pool: WorkflowPool
        let bus: ServiceBus
        let authority: TokenAuthority
        
        // MARK: - Initializer
        // MARK: - Public
        func admit(_ workflow: Workflow, by starter: String) async throws -> WorkflowRunner.Admission {
            try await runner.admit(
                workflow,
                inputs: [:],
                principal: starter,
                origin: .rpc,
                mode: .awaited
            )
        }
        
        /// The token the run's subprocess wrote out.
        func token(of workflow: Workflow, by starter: String) async throws -> String {
            let result = await runner.run(try await admit(workflow, by: starter))
            let written = try #require(result.output?.stringValue, "\(String(describing: result.failure))")
            
            return written.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        
        // MARK: - Private
    }
    
    // MARK: - Property
    /// An operator, a schedule's fire, a service, the subprocess of another
    /// run, and those `token.issue` names.
    private static let starters = [
        "system:admin",
        "system:schedule:nightly",
        "service:svc",
        "cli:other.yaml",
        "system:runner",
        "admin:me"
    ]
    
    private static let telling = """
        returns: String
        failing: anything
        result: { call: { procedure: shell, arguments: { command: ["/usr/bin/printenv", "FORGE_ACCESS_TOKEN"] } } }
        """
    
    private let temporary = TemporaryDirectory("run-identity")
    
    // MARK: - Initializer
    // MARK: - Test
    @Test("a run's token names its own workflow, and the pool names who started it", arguments: starters)
    func tokenNamesTheWorkflow(starter: String) async throws {
        // Given
        let sut = try harness(["who.yaml": Self.telling])
        let admission = try await sut.admit(try await sut.reader.workflow(at: "who.yaml"), by: starter)
        let row = await sut.pool.run(admission.runID)
        
        // When
        let result = await sut.runner.run(admission)
        
        // Then
        let written = try #require(result.output?.stringValue)
        let claims = try #require(sut.authority.verify(written.trimmingCharacters(in: .whitespacesAndNewlines)))
        #expect(claims.principal == "cli:who.yaml")
        #expect(claims.runID == admission.runID)
        #expect(row?.principal == starter)
    }
    
    @Test("a run a dispatch step starts holds a token of its own workflow, not its parent's", arguments: starters)
    func stepChildNamesItself(starter: String) async throws {
        // Given
        let sut = try harness(
            [
                "who.yaml": Self.telling,
                "parent.yaml": """
                returns: Any
                failing: anything
                result: { call: { procedure: dispatch, arguments: { path: who.yaml } } }
                """
            ],
            policy: [starter: ["parent.yaml"], "cli:parent.yaml": ["who.yaml"]]
        )
        
        // When
        let token = try await sut.token(of: try await sut.reader.workflow(at: "parent.yaml"), by: starter)
        
        // Then
        #expect(sut.authority.verify(token)?.principal == "cli:who.yaml")
    }
    
    @Test("a run of an inline spec acts under the sigil it is gated by")
    func inlineRunNamesTheSigil() async throws {
        // Given
        let sut = try harness([:])
        let workflow = try await sut.reader.inline([
            "returns": "String",
            "failing": "anything",
            "result": ["call": [
                "procedure": "shell",
                "arguments": ["command": ["/usr/bin/printenv", "FORGE_ACCESS_TOKEN"]]
            ]]
        ])
        
        // When
        let token = try await sut.token(of: workflow, by: "system:admin")
        
        // Then
        #expect(sut.authority.verify(token)?.principal == "cli:<inline>")
    }
    
    @Test("a run's token issues no token and passes no operator gate, whoever started the run", arguments: starters)
    func tokenIsNoOperators(starter: String) async throws {
        // Given
        let harness = try harness(["who.yaml": Self.telling])
        let token = try await harness.token(of: try await harness.reader.workflow(at: "who.yaml"), by: starter)
        let sut = RPCRouter(
            methods: TokenNamespace(authority: harness.authority).methods
                + [RPCMethod("test.operator", .unary(.operator) { _, _ in [:] })],
            authority: harness.authority
        )
        
        // When
        var passed: [String] = []
        
        for (method, principal) in [
            ("token.issue", "system:admin"),
            ("token.issue", "system:runner"),
            ("token.issue", "admin:me"),
            ("test.operator", "")
        ] {
            let request = RPCRequest(
                id: "1",
                method: method,
                params: ["token": .string(token), "principal": .string(principal)]
            )
            
            if (try? await sut.dispatch(request, isOwner: true)) != nil { passed.append("\(method) \(principal)") }
        }
        
        // Then
        #expect(passed.isEmpty)
    }
    
    @Test("what a run sends a service names the run's workflow as the sender", arguments: starters)
    func envelopeNamesTheWorkflow(starter: String) async throws {
        // Given
        let sut = try harness([
            "send.yaml": """
            returns: Any
            failing: anything
            result: { call: { procedure: send, arguments: { service: svc } } }
            """
        ])
        let service = StubService()
        _ = await sut.bus.register(service: "svc", schema: nil, sink: service)
        let admission = try await sut.admit(try await sut.reader.workflow(at: "send.yaml"), by: starter)
        
        // When
        let run = Task { await sut.runner.run(admission) }
        await sut.bus.deliverResult(service: "svc", messageID: try await service.messageID(), result: [:])
        _ = await run.value
        
        // Then
        #expect(service.frames.first?["envelope"]?["principal"] == "cli:send.yaml")
    }
    
    // MARK: - Public
    // MARK: - Private
    private func harness(
        _ sources: [String: String],
        policy: [String: [String]] = ["*": ["*"]]
    ) throws -> Harness {
        let directory = try temporary.make("workflows")
        
        for (path, source) in sources {
            try workflowFile(source).write(
                to: directory.appendingPathComponent(path),
                atomically: true,
                encoding: .utf8
            )
        }
        
        let reader = try WorkflowReader(directory: directory)
        let pool = WorkflowPool(maximumConcurrentSteps: Int.max, maximumActiveRuns: Int.max)
        let bus = ServiceBus()
        let workRegistry = WorkRegistry()
        let authority = TokenAuthority()
        let runner = WorkflowRunner(
            workflows: reader,
            eventBus: WorkflowEventBus(),
            policyStore: PolicyStore(seed: policy),
            pool: pool,
            workRegistry: workRegistry,
            tokenAuthority: authority,
            capabilities: CapabilitySet(
                shell: ShellExecutor(),
                agent: AgentService(backend: EchoBackend()),
                resources: ResourceReader(workingDirectory: WorkingDirectory(directory: nil)),
                services: ServiceMessenger(serviceBus: bus, workRegistry: workRegistry)
            )
        )
        
        return Harness(runner: runner, reader: reader, pool: pool, bus: bus, authority: authority)
    }
}
