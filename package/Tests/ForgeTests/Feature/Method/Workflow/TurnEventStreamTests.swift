//
//  TurnEventStreamTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/25/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("TurnEventStream Tests")
struct TurnEventStreamTests {
    private actor CollectingSink: EventSink {
        // MARK: - Property
        private(set) var lines: [JSONValue] = []
        
        // MARK: - Initializer
        // MARK: - Public
        func emit(_ frame: JSONValue) async {
            lines.append(frame)
        }
        
        /// The first line of the event, once it came.
        func line(of event: String) async throws -> JSONValue {
            for _ in 0 ..< 2000 {
                if let line = lines.first(where: { line in line["event"]?.stringValue == event }) { return line }
                
                try await Task.sleep(for: .milliseconds(10))
            }
            
            throw NotStreamed(event: event)
        }
        
        // MARK: - Private
    }
    
    private struct NotStreamed: Error {
        // MARK: - Property
        let event: String
        
        // MARK: - Initializer
        // MARK: - Public
        // MARK: - Private
    }
    
    /// A backend whose turn is what `turn` does with it, and whose answer is the text that returns.
    private struct ScriptedBackend: Backend {
        // MARK: - Property
        let turn: @Sendable (AgentInvocation) async throws -> String
        
        // MARK: - Initializer
        // MARK: - Public
        func invoke(_ invocation: AgentInvocation) async throws -> BackendResponse {
            BackendResponse(text: try await turn(invocation))
        }
        
        // MARK: - Private
    }
    
    private struct Harness {
        // MARK: - Property
        let method: WorkflowDispatchStreamMethod
        let authority: TokenAuthority
        
        // MARK: - Initializer
        // MARK: - Public
        func stream(_ path: String, into sink: CollectingSink) async throws {
            let token = authority.mint(TokenClaims(principal: "system:rpc"))
            
            try await method.handle(
                RPCRequest(
                    id: "r-turn",
                    method: "workflow.dispatch_stream",
                    params: ["token": .string(token), "path": .string(path)]
                ),
                claims: try #require(authority.verify(token)),
                sink: sink
            )
        }
        
        // MARK: - Private
    }
    
    // MARK: - Property
    private static let ask = """
        returns: String
        failing: anything
        result:
          call:
            procedure: invoke
            arguments:
              model: claude
              body:
                closure:
                  returns: String
                  body: [ { let: reply, value: { agent: hello } } ]
                  result: { ref: reply }
        """
    
    private let temporary = TemporaryDirectory("turn-event-stream")
    
    // MARK: - Initializer
    // MARK: - Test
    @Test("what a turn tells of reaches the stream while the turn still runs")
    func eventsComeWhileTheTurnRuns() async throws {
        // Given
        let (gate, open) = AsyncStream<Void>.makeStream()
        let sink = CollectingSink()
        let sut = try makeHarness(["ask.yaml": Self.ask]) { invocation in
            invocation.onEvent?(.message("let me look"))
            
            for await _ in gate {}
            
            invocation.onEvent?(.message("done"))
            
            return "done"
        }
        
        // When
        let stream = Task { try await sut.stream("ask.yaml", into: sink) }
        let message = try await sink.line(of: "agent.message")
        let isOver = await sink.lines.contains { line in line["event"]?.stringValue == "step.completed" }
        
        open.finish()
        try await stream.value
        
        // Then
        #expect(message["text"] == "let me look")
        #expect(!isOver)
        #expect(await sink.lines.last?["result"]?["output"] == "done")
    }
    
    @Test("a turn's events stand in their order between the start and the end of the step that sent it")
    func eventsStandInTheStepsOrder() async throws {
        // Given
        let long = String(repeating: "x", count: 2500)
        let use = ToolUse(id: "t1", name: "Bash", input: ["command": "ls"], command: "ls")
        let sink = CollectingSink()
        let sut = try makeHarness(["ask.yaml": Self.ask]) { invocation in
            invocation.onEvent?(.message(long))
            invocation.onEvent?(.toolStarted(use))
            invocation.onEvent?(.toolEnded(use, ToolOutcome(status: .failed, output: long)))
            invocation.onEvent?(.toolStarted(ToolUse(id: "t2", name: "Read", input: .null, isSubagents: true)))
            invocation.onEvent?(.message("done"))
            
            return "done"
        }
        
        // When
        try await sut.stream("ask.yaml", into: sink)
        
        // Then
        let lines = await sink.lines.filter { line in line["step"] == "reply" }
        let started = try #require(lines.first)
        
        #expect(lines.map { line in line["event"] } == [
            "step.started", "agent.message", "agent.tool_started", "agent.tool_ended", "agent.tool_started",
            "agent.message", "step.completed"
        ])
        
        for line in lines {
            #expect(line["kind"] == "workflow.event")
            #expect(line["workflow_name"] == "ask.yaml")
            
            for key in ["run_id", "root_id", "node_id", "parent_node_id"] {
                #expect(line[key] != nil && line[key] == started[key], "\(key)")
            }
        }
        
        #expect(lines[1]["text"] == .string(long))
        #expect(lines[1]["text_preview"] == .string(String(long.prefix(2000))))
        #expect(lines[1]["text_len"] == 2500)
        #expect(
            lines[2]["tool"] == [
                "id": "t1", "name": "Bash", "input": ["command": "ls"], "command": "ls", "subagent": false
            ]
        )
        #expect(lines[3]["tool"] == ["id": "t1", "name": "Bash"])
        #expect(lines[3]["status"] == "failed")
        #expect(lines[3]["output"] == .string(long))
        #expect(lines[3]["output_preview"] == .string(String(long.prefix(2000))))
        #expect(lines[3]["output_len"] == 2500)
        #expect(lines[4]["tool"] == ["id": "t2", "name": "Read", "input": .null, "subagent": true])
        #expect(lines[5]["text"] == lines[6]["output"])
    }
    
    @Test("a text the agent is handed is an event of the turn's step, before what the agent does next, and one it is not has none")
    func handedTextStandsWhereItWasHanded() async throws {
        // Given
        let sink = CollectingSink()
        let sut = try makeHarness(["told.yaml": """
            returns: String
            failing: anything
            result:
              call:
                procedure: invoke
                arguments:
                  model: claude
                  on:
                    call:
                      procedure: events
                      arguments:
                        tool_end:
                          closure:
                            parameters: [ use: Forge.ToolUse, outcome: Forge.ToolOutcome ]
                            result: { format: "after ${id}", with: { id: { ref: use.id } } }
                  body:
                    closure:
                      returns: String
                      body: [ { let: reply, value: { agent: hello } } ]
                      result: { ref: reply }
            """]) { invocation in
            let calls = try #require(invocation.toolCalls)
            
            for id in ["t1", "t2"] {
                let use = ToolUse(id: id, name: "Bash", input: .null)
                
                invocation.onEvent?(.toolStarted(use))
                _ = try await calls.toolWillStart(use)
                
                guard id == "t1" else { break }
                
                try await calls.toolDidEnd(use, outcome: ToolOutcome(output: "ran"))
                invocation.onEvent?(.message(await calls.takeContext(endedBy: use) ?? "nothing"))
            }
            
            return "done"
        }
        
        // When
        try await sut.stream("told.yaml", into: sink)
        
        // Then
        let lines = await sink.lines.filter { line in line["step"] == "reply" }
        
        #expect(lines.map { line in line["event"] } == [
            "step.started", "agent.tool_started", "agent.context_added", "agent.message", "agent.tool_started",
            "step.completed"
        ])
        
        let added = try #require(lines.first { line in line["event"] == "agent.context_added" })
        
        #expect(added["text"] == "after t1")
        #expect(added["text_preview"] == "after t1")
        #expect(added["text_len"] == 8)
        #expect(added["tool"] == ["id": "t1", "name": "Bash"])
        #expect(added["node_id"] == lines.first?["node_id"])
    }
    
    @Test("a turn a handler sends stands under the handler's step, and the body's under the body's")
    func handlersTurnStandsUnderItsOwnStep() async throws {
        // Given
        let sink = CollectingSink()
        let sut = try makeHarness(["boot.yaml": """
            returns: String
            failing: anything
            result:
              call:
                procedure: invoke
                arguments:
                  model: claude
                  on:
                    call:
                      procedure: events
                      arguments:
                        session_start: { closure: { body: [ { let: greeted, value: { agent: greet } } ] } }
                  body:
                    closure:
                      returns: String
                      body: [ { let: reply, value: { agent: hello } } ]
                      result: { ref: reply }
            """], turn: Self.echo)
        
        // When
        try await sut.stream("boot.yaml", into: sink)
        
        // Then
        let messages = await sink.lines.filter { line in line["event"] == "agent.message" }
        
        #expect(messages.map { line in line["step"] } == ["greeted", "reply"])
        #expect(messages.map { line in line["text"] } == ["said greet", "said hello"])
        
        for message in messages {
            let step = await sink.lines.first { line in
                line["event"] == "step.started" && line["step"] == message["step"]
            }
            
            #expect(message["node_id"] == step?["node_id"])
        }
        
        #expect(messages.first?["node_id"] != messages.last?["node_id"])
    }
    
    @Test("a child run's turn is told on its parent's stream, under the child's own step")
    func childsTurnStandsUnderTheChildsStep() async throws {
        // Given
        let sink = CollectingSink()
        let sut = try makeHarness([
            "parent.yaml": """
            returns: Any
            failing: [child_run_failed, timeout]
            body:
              - let: call
                value: { call: { procedure: dispatch, arguments: { path: ask.yaml } } }
            result: { ref: call }
            """,
            "ask.yaml": Self.ask
        ], turn: Self.echo)
        
        // When
        try await sut.stream("parent.yaml", into: sink)
        
        // Then
        let lines = await sink.lines
        let message = try #require(lines.first { line in line["event"] == "agent.message" })
        let step = try #require(lines.first { line in line["event"] == "step.started" && line["step"] == "reply" })
        
        #expect(message["workflow_name"] == "ask.yaml")
        #expect(message["run_id"] == step["run_id"])
        #expect(message["node_id"] == step["node_id"])
        #expect(message["run_id"] != lines.first?["result"]?["run_id"])
        #expect(message["root_id"] == lines.first?["result"]?["run_id"])
    }
    
    @Test("a turn that fails has told what came before, and the call it left open has no end")
    func failedTurnToldWhatCameBefore() async throws {
        // Given
        let sink = CollectingSink()
        let sut = try makeHarness(["ask.yaml": Self.ask]) { invocation in
            invocation.onEvent?(.message("trying"))
            invocation.onEvent?(.toolStarted(ToolUse(id: "t1", name: "Bash", input: .null)))
            
            throw BackendNonzeroExit("claude exit 1", exitCode: 1)
        }
        
        // When
        try await sut.stream("ask.yaml", into: sink)
        
        // Then
        let lines = await sink.lines
        let events = lines.filter { line in line["step"] == "reply" }.map { line in line["event"] }
        
        #expect(events == ["step.started", "agent.message", "agent.tool_started", "step.failed"])
        #expect(lines.last?["result"]?["status"] == "failed")
    }
    
    @Test("a dropped stream is sent nothing more, and the turn goes on")
    func droppedStreamIsSentNothingMore() async throws {
        // Given
        let (gate, open) = AsyncStream<Void>.makeStream()
        let sink = CollectingSink()
        let sut = try makeHarness(["ask.yaml": Self.ask]) { invocation in
            invocation.onEvent?(.message("before"))
            
            for await _ in gate {}
            
            invocation.onEvent?(.message("after"))
            
            return "after"
        }
        let (_, events) = await sut.method.eventBus.subscribe()
        let stream = Task { try await sut.stream("ask.yaml", into: sink) }
        
        _ = try await sink.line(of: "agent.message")
        
        // When
        stream.cancel()
        try await stream.value
        
        let sent = await sink.lines.count
        var told: [String] = []
        
        open.finish()
        
        for await event in events {
            if let text = event.text { told.append(text) }
            if event.kind == .workflowCompleted { break }
        }
        
        // Then
        #expect(told == ["before", "after"])
        #expect(await sink.lines.count == sent)
    }
    
    @Test("two turns side by side are each told under their own node")
    func turnsSideBySideAreToldApart() async throws {
        // Given
        let arrived = OrderedCollector<String>()
        let sink = CollectingSink()
        let pieces = ["left", "right"].map { side in
            """
                      - - \(side)
                        - closure:
                            returns: String
                            result:
                              call:
                                procedure: invoke
                                arguments:
                                  model: claude
                                  body:
                                    closure:
                                      returns: String
                                      body: [ { let: reply, value: { agent: \(side) } } ]
                                      result: { ref: reply }
            """
        }
        let fan = """
            returns: "Dictionary<String, String>"
            failing: anything
            result:
              call:
                procedure: Standard.Concurrent.allKeyed
                arguments:
                  - dictionary:
            """
        let sut = try makeHarness(["fan.yaml": ([fan] + pieces).joined(separator: "\n")]) { invocation in
            invocation.onEvent?(.message("\(invocation.prompt) begins"))
            arrived.append(invocation.prompt)
            
            while arrived.elements.count < 2 { try await Task.sleep(for: .milliseconds(5)) }
            
            invocation.onEvent?(.message("\(invocation.prompt) ends"))
            
            return "\(invocation.prompt) ends"
        }
        
        // When
        try await sut.stream("fan.yaml", into: sink)
        
        // Then
        let lines = await sink.lines
        let completed = lines.filter { line in line["event"] == "step.completed" && line["step"] == "reply" }
        
        #expect(completed.count == 2)
        
        for step in completed {
            let texts = lines
                .filter { line in line["event"] == "agent.message" && line["node_id"] == step["node_id"] }
                .compactMap { line in line["text"]?.stringValue }
            let side = try #require(step["output"]?.stringValue?.split(separator: " ").first)
            
            #expect(texts == ["\(side) begins", "\(side) ends"])
        }
    }
    
    @Test("the summary a compaction asks for is no message of a step")
    func compactionsSummaryIsNotTold() async throws {
        // Given
        let asked = OrderedCollector<Bool>()
        let sink = CollectingSink()
        let sut = try makeHarness(["compact.yaml": """
            failing: anything
            body:
              - value:
                  call:
                    procedure: invoke
                    arguments:
                      model: claude
                      body:
                        closure:
                          body:
                            - let: one
                              value: { agent: first }
                            - let: cut
                              value: { call: { procedure: compact } }
                            - let: two
                              value: { agent: second }
            """]) { invocation in
            asked.append(invocation.isSummaryRequest)
            invocation.onEvent?(.message("said"))
            
            return "said"
        }
        
        // When
        try await sut.stream("compact.yaml", into: sink)
        
        // Then
        let messages = await sink.lines.filter { line in line["event"] == "agent.message" }
        
        #expect(asked.elements == [false, true, false])
        #expect(messages.map { line in line["step"] } == ["one", "two"])
    }
    
    // MARK: - Public
    // MARK: - Private
    private static let echo: @Sendable (AgentInvocation) async throws -> String = { invocation in
        invocation.onEvent?(.message("said \(invocation.prompt)"))
        
        return "said \(invocation.prompt)"
    }
    
    private func makeHarness(
        _ sources: [String: String],
        turn: @escaping @Sendable (AgentInvocation) async throws -> String
    ) throws -> Harness {
        for (path, source) in sources { try temporary.write(workflowFile(source), to: path) }
        
        let reader = try WorkflowReader(directory: try temporary.make())
        let bus = WorkflowEventBus()
        let authority = TokenAuthority()
        let registry = WorkRegistry()
        let runner = WorkflowRunner(
            workflows: reader,
            eventBus: bus,
            policyStore: PolicyStore(seed: ["*": ["*"]]),
            pool: WorkflowPool(maximumConcurrentSteps: Int.max, maximumActiveRuns: Int.max),
            workRegistry: registry,
            tokenAuthority: authority,
            capabilities: CapabilitySet(
                shell: ShellExecutor(),
                agent: AgentService(backend: ScriptedBackend(turn: turn)),
                resources: ResourceReader(workingDirectory: WorkingDirectory(directory: nil)),
                services: ServiceMessenger(serviceBus: ServiceBus(), workRegistry: WorkRegistry())
            )
        )
        
        return Harness(
            method: WorkflowDispatchStreamMethod(
                dispatchMethod: WorkflowDispatchMethod(runner: runner, workflows: reader, workRegistry: registry),
                eventBus: bus
            ),
            authority: authority
        )
    }
}
