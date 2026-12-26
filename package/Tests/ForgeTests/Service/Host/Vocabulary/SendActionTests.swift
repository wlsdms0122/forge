//
//  SendActionTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/24/26.
//

@testable import Forge
import Foundation
import Testing
import Warp

@Suite("SendAction Tests")
struct SendActionTests {
    /// A turn that makes one tool call, told of to whoever observes it.
    private struct ToolCallingBackend: Backend {
        // MARK: - Property
        // MARK: - Initializer
        // MARK: - Public
        func invoke(_ invocation: AgentInvocation) async throws -> BackendResponse {
            let use = ToolUse(id: "call-1", name: "Bash", input: ["command": "ls"])
            
            _ = try await invocation.toolCalls?.toolWillStart(use)
            try await invocation.toolCalls?.toolDidEnd(use, outcome: ToolOutcome(output: "ran"))
            
            return BackendResponse(text: invocation.prompt, durationMs: 1)
        }
        
        // MARK: - Private
    }
    
    private struct Harness {
        // MARK: - Property
        let runner: WorkflowRunner
        let reader: WorkflowReader
        let pool: WorkflowPool
        let bus: ServiceBus
        let messenger: ServiceMessenger
        
        // MARK: - Initializer
        // MARK: - Public
        func run(_ runID: String, correlator: String? = nil) -> Task<WorkflowRunResult, any Error> {
            Task {
                try await runner.dispatch(
                    try await reader.workflow(at: "sut.yaml"),
                    inputs: [:],
                    principal: "cli:sut.yaml",
                    origin: .manual,
                    correlator: correlator,
                    runID: runID,
                    mode: .awaited
                )
            }
        }
        
        // MARK: - Private
    }
    
    // MARK: - Property
    private static let asking = """
    returns: Any
    failing: [service_failed, service_unavailable, timeout]
    result: { call: { procedure: send, arguments: { service: svc, payload: { dictionary: { text: hi, n: 1 } } } } }
    """
    
    private static let handling = """
    returns: String
    failing: anything
    result:
      call:
        procedure: invoke
        arguments:
          on:
            call:
              procedure: events
              arguments:
                tool_start:
                  closure:
                    parameters: [ use: Forge.ToolUse ]
                    returns: Forge.ToolDecision?
                    body:
                      - let: answer
                        value: { call: { procedure: send, arguments: { service: svc } } }
                    result: null
          body: { closure: { returns: String, result: { agent: hello } } }
    """
    
    private let temporary = TemporaryDirectory("send-action")
    
    // MARK: - Initializer
    // MARK: - Test
    @Test("send hands the service its payload and returns what the service answers as it is")
    func answerIsReturnedAsItIs() async throws {
        // Given
        let answer: JSONValue = ["said": "hello", "list": [1, 2.5, .null, true], "nested": ["a": [:]]]
        let harness = try harness(Self.asking)
        let service = StubService()
        _ = await harness.bus.register(service: "svc", schema: nil, sink: service)
        
        // When
        let sut = harness.run("wf-asks")
        await harness.bus.deliverResult(service: "svc", messageID: try await service.messageID(), result: answer)
        
        // Then
        let result = try await sut.value
        #expect(result.output == answer)
        #expect(service.frames.first?["payload"] == ["text": "hi", "n": 1])
        #expect(service.kinds == ["service.message"])
    }
    
    @Test("a payload left out is an empty dictionary")
    func payloadDefaultsToEmpty() async throws {
        // Given
        let harness = try harness("""
        returns: Any
        failing: anything
        result: { call: { procedure: send, arguments: { service: svc } } }
        """)
        let service = StubService()
        _ = await harness.bus.register(service: "svc", schema: nil, sink: service)
        
        // When
        let sut = harness.run("wf-asks")
        await harness.bus.deliverResult(service: "svc", messageID: try await service.messageID(), result: [:])
        
        // Then
        #expect(try await sut.value.failure == nil)
        #expect(service.frames.first?["payload"] == [:])
    }
    
    @Test("the envelope names the run, as it does for a service.send the run's token makes")
    func envelopeNamesTheRun() async throws {
        // Given
        let harness = try harness(Self.asking)
        let service = StubService()
        _ = await harness.bus.register(service: "svc", schema: nil, sink: service)
        let sut = harness.run("wf-asks", correlator: "c-1")
        let messageID = try await service.messageID()
        
        // When
        _ = try await ServiceSendMethod(messenger: harness.messenger).handle(
            RPCRequest(id: "1", method: "service.send", params: ["service": "svc", "async": true]),
            claims: TokenClaims(principal: "cli:sut.yaml", runID: "wf-asks")
        )
        
        // Then
        let envelopes = service.frames.map { frame in frame["envelope"] }
        await harness.bus.deliverResult(service: "svc", messageID: messageID, result: [:])
        _ = try await sut.value
        #expect(envelopes.first??["run_id"] == "wf-asks")
        #expect(envelopes.first??["root_id"] == "wf-asks")
        #expect(envelopes.first??["correlator"] == "c-1")
        #expect(envelopes.first??["origin"] == DispatchOrigin.manual.jsonValue)
        #expect(envelopes.first??["principal"] == "cli:sut.yaml")
        #expect(envelopes.count == 2 && envelopes[0] == envelopes[1])
    }
    
    @Test(
        "two runs wait for their answers at once where there is one step slot, in the body and in a tool handler",
        arguments: [asking, handling]
    )
    func waitHoldsNoStepSlot(source: String) async throws {
        // Given
        let harness = try harness(source, slots: 1)
        let service = StubService()
        _ = await harness.bus.register(service: "svc", schema: nil, sink: service)
        
        // When
        let runs = [harness.run("wf-a"), harness.run("wf-b")]
        let messageIDs = [try await service.messageID(0), try await service.messageID(1)]
        
        // Then
        let states = await harness.pool.snapshot().map(\.state)
        #expect(states == [.running, .running])
        #expect(await harness.pool.freeSlots == 1)
        
        for messageID in messageIDs {
            await harness.bus.deliverResult(service: "svc", messageID: messageID, result: [:])
        }
        
        for run in runs {
            #expect(try await run.value.failure == nil)
        }
    }
    
    @Test("a service's error fails the step with service_failed and the service's message, which a catch reads")
    func serviceErrorIsCaught() async throws {
        // Given
        let harness = try harness(Self.catching())
        let service = StubService()
        _ = await harness.bus.register(service: "svc", schema: nil, sink: service)
        
        // When
        let sut = harness.run("wf-asks")
        await harness.bus.deliverError(service: "svc", messageID: try await service.messageID(), message: "no such room")
        
        // Then
        #expect(try await sut.value.output == ["type": "service_failed", "message": "no such room", "details": [:]])
    }
    
    @Test("a name no service is registered under fails the step with service_unavailable, which a catch reads")
    func unregisteredServiceIsCaught() async throws {
        // Given
        let harness = try harness(Self.catching())
        
        // When
        let result = try await harness.run("wf-asks").value
        
        // Then
        #expect(result.output?["type"] == "service_unavailable")
    }
    
    @Test(
        "a service that leaves or is replaced while a run waits fails the run as unavailable, not cancelled",
        arguments: [false, true]
    )
    func leavingServiceFailsTheRun(isReplaced: Bool) async throws {
        // Given
        let harness = try harness(Self.asking)
        let successor = StubService()
        
        // When
        let result = try await Self.leave(harness, successor: isReplaced ? successor : nil)
        
        // Then
        #expect(result.failure?.kind == .work)
        #expect(result.failure?.object.type == "ServiceUnavailable")
        #expect(successor.frames == [], "the payload is not sent again")
    }
    
    @Test("a catch takes a service that left while the run waited")
    func leavingServiceIsCaught() async throws {
        // Given
        let harness = try harness(Self.catching())
        
        // When
        let result = try await Self.leave(harness, successor: nil)
        
        // Then
        #expect(result.output?["type"] == "service_unavailable")
    }
    
    @Test("no answer within timeout fails the step with timeout and its seconds, and cancels the message once, after it")
    func timeoutCancelsTheMessage() async throws {
        // Given
        let harness = try harness(Self.catching(timeout: "1.0"))
        let service = StubService(messageDelay: .milliseconds(1500))
        _ = await harness.bus.register(service: "svc", schema: nil, sink: service)
        
        // When
        let result = try await harness.run("wf-asks").value
        
        // Then
        #expect(result.output?["type"] == "timeout")
        #expect(result.output?["details"] == ["seconds": 1.0])
        try await Self.expectOneCancellation(of: service)
    }
    
    @Test("a step without a timeout waits on while its run does, and returns the answer that comes")
    func waitWithoutATimeoutHasNoEnd() async throws {
        // Given
        let harness = try harness(Self.asking)
        let service = StubService()
        _ = await harness.bus.register(service: "svc", schema: nil, sink: service)
        let sut = harness.run("wf-asks")
        let messageID = try await service.messageID()
        
        // When
        try await Task.sleep(for: .seconds(2))
        let states = await harness.pool.snapshot().map(\.state)
        await harness.bus.deliverResult(service: "svc", messageID: messageID, result: ["late": true])
        
        // Then
        #expect(states == [.running])
        #expect(try await sut.value.output == ["late": true])
        #expect(service.kinds == ["service.message"])
    }
    
    @Test("a cancelled run cancels its message once, after it, in the body and in a tool handler", arguments: [asking, handling])
    func cancelledRunCancelsTheMessage(source: String) async throws {
        // Given
        let harness = try harness(source)
        let service = StubService()
        _ = await harness.bus.register(service: "svc", schema: nil, sink: service)
        let sut = harness.run("wf-asks")
        _ = try await service.messageID()
        
        // When
        await harness.pool.cancel(runID: "wf-asks")
        
        // Then
        #expect(try await sut.value.failure?.kind == .cancelled)
        try await Self.expectOneCancellation(of: service)
    }
    
    // MARK: - Public
    // MARK: - Private
    /// A workflow that returns what its catch reads of the failure of a send.
    private static func catching(timeout: String = "null") -> String {
        """
        returns: "Dictionary<String, Any>"
        body:
          - var: caught
            type: "Dictionary<String, Any>"
            value: { dictionary: [] }
          - let: asked
            value:
              try:
                body:
                  - value: { call: { procedure: send, arguments: { service: svc, timeout: \(timeout) } } }
                catch:
                  - set: caught
                    value:
                      dictionary:
                        - [type, { ref: asked.type }]
                        - [message, { ref: asked.message }]
                        - [details, { ref: asked.details }]
        result: { ref: caught }
        """
    }
    
    /// Runs the workflow and has the service leave, for a successor where there is one, as the run waits.
    private static func leave(_ harness: Harness, successor: StubService?) async throws -> WorkflowRunResult {
        let service = StubService()
        let handle = await harness.bus.register(service: "svc", schema: nil, sink: service)
        let run = harness.run("wf-asks")
        _ = try await service.messageID()
        
        if let successor {
            _ = await harness.bus.register(service: "svc", schema: nil, sink: successor)
        } else {
            await harness.bus.unregister(service: "svc", handle: handle)
        }
        
        return try await run.value
    }
    
    private static func expectOneCancellation(of service: StubService) async throws {
        let cancelled = try await service.messageID(1)
        
        try await Task.sleep(for: .milliseconds(100))
        
        #expect(service.kinds == ["service.message", "service.message_cancelled"])
        #expect(try await service.messageID() == cancelled)
    }
    
    private func harness(_ source: String, slots: Int = 4) throws -> Harness {
        let directory = try temporary.make("workflows")
        
        try workflowFile(source).write(
            to: directory.appendingPathComponent("sut.yaml"),
            atomically: true,
            encoding: .utf8
        )
        
        let reader = try WorkflowReader(directory: directory)
        let pool = WorkflowPool(maximumConcurrentSteps: slots, maximumActiveRuns: Int.max)
        let bus = ServiceBus()
        let workRegistry = WorkRegistry()
        let messenger = ServiceMessenger(serviceBus: bus, workRegistry: workRegistry)
        let runner = WorkflowRunner(
            workflows: reader,
            eventBus: WorkflowEventBus(),
            policyStore: PolicyStore(seed: ["*": ["*"]]),
            pool: pool,
            workRegistry: workRegistry,
            tokenAuthority: TokenAuthority(),
            capabilities: CapabilitySet(
                shell: ShellExecutor(),
                agent: AgentService(backend: ToolCallingBackend()),
                resources: ResourceReader(workingDirectory: WorkingDirectory(directory: nil)),
                services: messenger
            )
        )
        
        return Harness(runner: runner, reader: reader, pool: pool, bus: bus, messenger: messenger)
    }
}
