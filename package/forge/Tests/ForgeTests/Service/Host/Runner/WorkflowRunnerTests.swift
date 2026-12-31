//
//  WorkflowRunnerTests.swift
//  ForgeTests
//
//  Created by JSilver on 8/9/26.
//

@testable import Forge
import Foundation
import Testing
import Warp

@Suite("WorkflowRunner Tests")
struct WorkflowRunnerTests {
    private struct Harness {
        // MARK: - Property
        let runner: WorkflowRunner
        let reader: WorkflowReader
        let eventBus: WorkflowEventBus
        let pool: WorkflowPool
        
        // MARK: - Initializer
        // MARK: - Public
        func dispatch(
            _ workflow: Workflow,
            inputs: [String: Warp.Value] = [:],
            runID: String? = nil
        ) async throws -> WorkflowRunResult {
            try await runner.dispatch(
                workflow,
                inputs: inputs,
                principal: "cli:\(workflow.path)",
                origin: .rpc,
                runID: runID,
                mode: .awaited
            )
        }
        
        // MARK: - Private
    }
    
    /// A backend whose call ends only by cancellation, which it meets as
    /// Swift's `CancellationError`.
    private struct SleepingBackend: Backend {
        // MARK: - Property
        // MARK: - Initializer
        // MARK: - Public
        func invoke(_ invocation: AgentInvocation) async throws -> BackendResponse {
            try await Task.sleep(for: .seconds(10))
            
            return BackendResponse(text: "", usage: nil, toolEvents: [], stdoutLength: 0, durationMs: 1)
        }
        
        // MARK: - Private
    }
    
    /// A backend whose call is cancelled underneath it, as a transport
    /// reports a cancelled request.
    private struct CancelledBackend: Backend {
        // MARK: - Property
        // MARK: - Initializer
        // MARK: - Public
        func invoke(_ invocation: AgentInvocation) async throws -> BackendResponse {
            throw CancellationError()
        }
        
        // MARK: - Private
    }
    
    /// A backend that exits by the signal its cancelled call is ended with, as
    /// a command does.
    private struct SignalledBackend: Backend {
        // MARK: - Property
        let began: AsyncStream<Void>.Continuation
        
        // MARK: - Initializer
        // MARK: - Public
        func invoke(_ invocation: AgentInvocation) async throws -> BackendResponse {
            began.yield()
            try? await Task.sleep(for: .seconds(10))
            
            throw BackendNonzeroExit("exit 143", exitCode: 143)
        }
        
        // MARK: - Private
    }
    
    /// A backend whose every turn makes two calls named after its prompt. It
    /// answers the end of `<prompt> ran`, and leaves `<prompt> left` open, whose
    /// end is told once the turn is over.
    private final class CallingBackend: Backend, @unchecked Sendable {
        final class Session: BackendSession, @unchecked Sendable {
            // MARK: - Property
            let id: String
            
            // MARK: - Initializer
            init(id: String) {
                self.id = id
            }
            
            // MARK: - Public
            // MARK: - Private
        }
        
        /// A turn, with what came of the call it ended.
        struct Turn: Sendable {
            // MARK: - Property
            let prompt: String
            let session: String?
            let decision: ToolDecision?
            let context: String?
            
            // MARK: - Initializer
            // MARK: - Public
            // MARK: - Private
        }
        
        // MARK: - Property
        let turns = OrderedCollector<Turn>()
        
        // MARK: - Initializer
        // MARK: - Public
        func invoke(_ invocation: AgentInvocation) async throws -> BackendResponse {
            let (ran, left) = (Self.use("\(invocation.prompt) ran"), Self.use("\(invocation.prompt) left"))
            let decision = try await invocation.toolCalls?.toolWillStart(ran)
            
            if decision == nil { try await invocation.toolCalls?.toolDidEnd(ran, outcome: ToolOutcome(output: "")) }
            
            turns.append(
                Turn(
                    prompt: invocation.prompt,
                    session: (invocation.session as? Session)?.id,
                    decision: decision,
                    context: await invocation.toolCalls?.takeContext(endedBy: ran, limit: nil)
                )
            )
            
            _ = try await invocation.toolCalls?.toolWillStart(left)
            
            return BackendResponse(
                text: "said \(invocation.prompt)",
                toolEvents: [ran, left].map { use in ToolEvent(id: use.id, name: use.name) }
            )
        }
        
        func openSession() -> any BackendSession { Session(id: UUID().uuidString) }
        
        func record(of session: any BackendSession) throws -> JSONValue {
            .string((session as? Session)?.id ?? "")
        }
        
        func session(from record: JSONValue) throws -> any BackendSession {
            Session(id: record.stringValue ?? "")
        }
        
        // MARK: - Private
        private static func use(_ id: String) -> ToolUse {
            ToolUse(id: id, name: "Bash", input: .null)
        }
    }
    
    // MARK: - Property
    private let temporary = TemporaryDirectory("spec-runner")
    
    // MARK: - Initializer
    // MARK: - Test
    @Test("runs a procedure and returns a result with the value it returns")
    func runReturnsItsValue() async throws {
        // Given
        let harness = try makeRunner(workflows: [
            "hello.yaml": """
            parameters: [ msg: String ]
            returns: "Dictionary<String, Any>"
            result: { dictionary: [ [text, { format: "hi ${msg}", with: { msg: { ref: msg } } }] ] }
            """
        ])
        let workflow = try await harness.reader.workflow(at: "hello.yaml")
        
        // When
        let result = try await harness.dispatch(
            workflow,
            inputs: ["msg": .string("there")]
        )
        
        // Then
        #expect(result.failure == nil)
        #expect(result.workflowName == "hello.yaml")
        #expect(result.output == ["text": "hi there"])
    }
    
    @Test(
        "a run's result is the value it returns as JSON, whatever its kind",
        arguments: [
            (
                "uses: [Forge, Native]\nprocedures:\n  main:\n    access: public\n    returns: Forge.Origin\n    result: { call: { procedure: Forge.origin } }",
                ["kind": "rpc", "id": .null]
            ),
            ("returns: \"Dictionary<String, Int>\"\nresult: { dictionary: [ [a, 1] ] }", ["a": 1]),
            ("returns: \"Array<Int>\"\nresult: [ 1, 2 ]", [1, 2]),
            ("returns: String\nresult: hi", "hi"),
            ("returns: \"String?\"\nresult: null", .null)
        ] as [(String, JSONValue)]
    )
    func runResultIsTheReturnedValue(source: String, expected: JSONValue) async throws {
        // Given
        let harness = try makeRunner(workflows: ["plain.yaml": source])
        let workflow = try await harness.reader.workflow(at: "plain.yaml")
        
        // When
        let result = try await harness.dispatch(workflow)
        
        // Then
        #expect(result.failure == nil)
        #expect(result.output == expected)
    }
    
    @Test(
        "a run returning a value JSON cannot hold fails, naming what could not be written",
        arguments: [
            (
                "returns: \"() -> String\"\nresult: { closure: { returns: String, result: hi } }",
                "a procedure has no JSON form"
            ),
            (
                "returns: \"Dictionary<Hashable, Int>\"\nresult: { dictionary: [ [1, 1], [\"1\", 2] ] }",
                "two keys of a dictionary write the one JSON key '1'"
            )
        ]
    )
    func unwritableReturnFailsTheRun(source: String, message: String) async throws {
        // Given
        let harness = try makeRunner(workflows: ["plain.yaml": source])
        let workflow = try await harness.reader.workflow(at: "plain.yaml")
        
        // When
        let result = try await harness.dispatch(workflow)
        
        // Then
        #expect(result.failure?.kind == .fault)
        #expect(result.failure?.object.type == "UnwritableValue")
        #expect(result.failure?.object.message == message)
    }
    
    @Test("a shell step runs over the live seam")
    func shellStepRunsThroughLiveSeam() async throws {
        // Given
        let harness = try makeRunner(workflows: [
            "say.yaml": """
            returns: "Dictionary<String, Any>"
            failing: [nonzero_exit, timeout]
            body:
              - let: say
                value: { call: { procedure: shell, arguments: { command: ["/bin/echo", "ok"] } } }
            result: { dictionary: [ [out, { ref: say }] ] }
            """
        ])
        let workflow = try await harness.reader.workflow(at: "say.yaml")
        
        // When
        let result = try await harness.dispatch(workflow)
        
        // Then
        #expect(result.failure == nil)
        guard case let .string(out)? = result.output?.objectValue?["out"] else {
            Issue.record("must be a string: \(String(describing: result.output))")
            return
        }
        #expect(out.contains("ok"))
    }
    
    @Test("invoke/agent steps run over the agent seam")
    func agentStepRunsThroughLiveSeam() async throws {
        // Given
        let harness = try makeRunner(workflows: [
            "ask.yaml": """
            returns: "Dictionary<String, Any>"
            failing: anything
            body:
              - let: session
                value:
                  call:
                    procedure: invoke
                    arguments: { model: claude, body: { closure: { returns: String, result: { agent: hello } } } }
            result: { dictionary: [ [reply, { ref: session }] ] }
            """
        ])
        let workflow = try await harness.reader.workflow(at: "ask.yaml")
        
        // When
        let result = try await harness.dispatch(workflow)
        
        // Then
        #expect(result.failure == nil)
        #expect(result.output == ["reply": "echo:hello"])
    }
    
    @Test("a run ending in abort is reported as a work failure")
    func abortedRunMapsToWorkFailure() async throws {
        // Given
        let harness = try makeRunner(workflows: [
            "boom.yaml": """
            failing: [aborted]
            body:
              - value: { abort: "boom reason" }
            """
        ])
        let workflow = try await harness.reader.workflow(at: "boom.yaml")
        
        // When
        let result = try await harness.dispatch(workflow)
        
        // Then
        #expect(result.failure?.kind == .work)
        #expect(result.failure?.object.message.contains("boom reason") == true)
        #expect(result.output == nil)
    }
    
    @Test("a run ending in a failure of the language reports the language's name for it")
    func languageFailureKeepsItsName() async throws {
        // Given
        let harness = try makeRunner(workflows: [
            "boom.yaml": """
            failing: [aborted]
            body:
              - value: { abort: "boom reason" }
            """
        ])
        let workflow = try await harness.reader.workflow(at: "boom.yaml")
        
        // When
        let sut = try await harness.dispatch(workflow)
        
        // Then
        #expect(sut.failure?.object.type == "aborted")
    }
    
    @Test(
        "inputs that do not fit main fail the run with InputValidationError",
        arguments: [
            ([:], "was given nothing for 'tag'"),
            (["tag": .int(1)], "'tag'"),
            (["tag": .string("x"), "extra": .string("y")], "declares no parameter 'extra'"),
            (["tag": .string("x"), "": .string("y")], "declares no parameter ''")
        ] as [([String: Warp.Value], String)]
    )
    func unfitInputsFailWithInputValidationError(
        inputs: [String: Warp.Value],
        message: String
    ) async throws {
        // Given
        let harness = try makeRunner(workflows: [
            "tagged.yaml": """
            parameters: [ tag: String ]
            returns: String
            result: { ref: tag }
            """
        ])
        let workflow = try await harness.reader.workflow(at: "tagged.yaml")
        
        // When
        let sut = try await harness.dispatch(workflow, inputs: inputs)
        
        // Then
        #expect(sut.failure?.kind == .fault)
        #expect(sut.failure?.object.type == "InputValidationError")
        #expect(sut.failure?.object.message.contains(message) == true)
    }
    
    @Test("dispatch runs a child spec under the working directory as a new run and returns the value it returns")
    func dispatchRunsChildSpec() async throws {
        // Given
        let harness = try makeRunner(
            workflows: [
                "parent.yaml": """
                returns: Any
                failing: [child_run_failed, timeout]
                body:
                  - let: call
                    value: { call: { procedure: dispatch, arguments: { path: child.yaml, inputs: { dictionary: [ [msg, hello] ] } } } }
                result: { ref: call }
                """,
                "child.yaml": """
                parameters: [ msg: String ]
                returns: String
                result: { format: "child got ${msg}", with: { msg: { ref: msg } } }
                """
            ],
            policy: ["cli:parent.yaml": ["parent.yaml", "child.yaml"]]
        )
        let workflow = try await harness.reader.workflow(at: "parent.yaml")
        
        // When
        let result = try await harness.dispatch(workflow)
        
        // Then
        #expect(result.failure == nil)
        #expect(result.output == "child got hello")
    }
    
    @Test("a child a dispatch step runs is under its parent's root and correlator")
    func dispatchedChildSharesTheRootAndCorrelator() async throws {
        // Given
        let harness = try makeRunner(workflows: [
            "parent.yaml": """
            failing: [child_run_failed, timeout]
            body:
              - value: { call: { procedure: dispatch, arguments: { path: child.yaml } } }
            """,
            "child.yaml": """
            failing: [nonzero_exit, timeout]
            body:
              - value: { call: { procedure: shell, arguments: { command: ["/bin/sleep", "1"] } } }
            """
        ])
        let workflow = try await harness.reader.workflow(at: "parent.yaml")
        let runner = harness.runner
        let run = Task {
            try await runner.dispatch(
                workflow,
                inputs: [:],
                principal: "cli:parent.yaml",
                origin: .rpc,
                correlator: "C",
                runID: "wf-parent",
                mode: .awaited
            )
        }
        
        // When
        var child: WorkRecord?
        
        for _ in 0..<40 where child == nil {
            try await Task.sleep(for: .milliseconds(50))
            
            if let info = await harness.pool.snapshot().first(where: { info in info.workflowName == "child.yaml" }) {
                child = await runner.workRegistry.lookup(runID: info.runID)
            }
        }
        
        _ = try await run.value
        
        // Then
        let sut = try #require(child)
        #expect(sut.rootID == "wf-parent")
        #expect(sut.correlator == "C")
    }
    
    @Test("a dictionary a child returns reaches the parent with its keys as they are, which a cast reads")
    func dispatchHandsAChildDictionaryToACast() async throws {
        // Given
        let harness = try makeRunner(
            workflows: [
                "parent.yaml": """
                returns: String
                failing: [child_run_failed, timeout, cast_refused]
                body:
                  - let: call
                    value: { call: { procedure: dispatch, arguments: { path: child.yaml } } }
                  - let: echoed
                    value: { as: { of: { ref: call }, type: "Dictionary<Int, String>" } }
                result: { ref: 'echoed[1]' }
                """,
                "child.yaml": """
                returns: "Dictionary<Int, String>"
                result: { dictionary: [ [1, child said] ] }
                """
            ],
            policy: ["cli:parent.yaml": ["parent.yaml", "child.yaml"]]
        )
        let workflow = try await harness.reader.workflow(at: "parent.yaml")
        
        // When
        let result = try await harness.dispatch(workflow)
        
        // Then
        #expect(result.failure == nil)
        #expect(result.output == "child said")
    }
    
    @Test("a struct a child returns reaches the parent as that struct, which a cast reads")
    func dispatchHandsAChildStructAsItself() async throws {
        // Given
        let harness = try makeRunner(
            workflows: [
                "parent.yaml": """
                types:
                  Point: { struct: { x: Int } }
                uses: [Forge]
                procedures:
                  main:
                    access: public
                    returns: Int
                    failing: [child_run_failed, timeout, cast_refused]
                    body:
                      - let: call
                        value: { call: { procedure: dispatch, arguments: { path: child.yaml } } }
                      - let: point
                        value: { as: { of: { ref: call }, type: Point } }
                    result: { ref: point.x }
                """,
                "child.yaml": """
                types:
                  Point: { struct: { x: Int } }
                procedures:
                  main:
                    access: public
                    returns: Point
                    result: { struct: { x: 1 } }
                """
            ],
            policy: ["cli:parent.yaml": ["parent.yaml", "child.yaml"]]
        )
        let workflow = try await harness.reader.workflow(at: "parent.yaml")
        
        // When
        let result = try await harness.dispatch(workflow)
        
        // Then
        #expect(result.output == 1)
    }
    
    @Test("a struct a parent hands a child reaches the child as that struct")
    func dispatchHandsAParentStructAsItself() async throws {
        // Given
        let harness = try makeRunner(
            workflows: [
                "parent.yaml": """
                types:
                  Point: { struct: { x: Int } }
                uses: [Forge]
                procedures:
                  main:
                    access: public
                    returns: Int
                    failing: [child_run_failed, timeout, cast_refused]
                    body:
                      - let: point
                        type: Point
                        value: { struct: { x: 2 } }
                      - let: call
                        value: { call: { procedure: dispatch, arguments: { path: child.yaml, inputs: { dictionary: [ [p, { ref: point }] ] } } } }
                      - let: x
                        value: { as: { of: { ref: call }, type: Int } }
                    result: { ref: x }
                """,
                "child.yaml": """
                types:
                  Point: { struct: { x: Int } }
                procedures:
                  main:
                    access: public
                    parameters: [ p: Point ]
                    returns: Int
                    result: { ref: p.x }
                """
            ],
            policy: ["cli:parent.yaml": ["parent.yaml", "child.yaml"]]
        )
        let workflow = try await harness.reader.workflow(at: "parent.yaml")
        
        // When
        let result = try await harness.dispatch(workflow)
        
        // Then
        #expect(result.failure == nil)
        #expect(result.output == 2)
    }
    
    @Test("a child returning a value JSON cannot hold fails, and its parent faults")
    func dispatchOfAnUnwritableChildFaults() async throws {
        // Given
        let harness = try makeRunner(
            workflows: [
                "parent.yaml": """
                returns: Any
                failing: [child_run_failed, timeout]
                body:
                  - let: call
                    value: { call: { procedure: dispatch, arguments: { path: child.yaml } } }
                result: { ref: call }
                """,
                "child.yaml": """
                returns: "() -> String"
                result: { closure: { returns: String, result: hi } }
                """
            ],
            policy: ["cli:parent.yaml": ["parent.yaml", "child.yaml"]]
        )
        let workflow = try await harness.reader.workflow(at: "parent.yaml")
        
        // When
        let result = try await harness.dispatch(workflow)
        
        // Then
        #expect(result.failure?.kind == .fault)
        #expect(result.failure?.object.type == "ChildRunFaulted")
        #expect(result.failure?.object.message.contains("UnwritableValue") == true)
    }
    
    @Test("a child refusing the inputs a parent hands it faults the parent past its catch")
    func dispatchOfUnfitInputsFaults() async throws {
        // Given
        let harness = try makeRunner(
            workflows: [
                "parent.yaml": """
                returns: String
                failing: [timeout]
                body:
                  - var: got
                    type: String
                    value: none
                  - let: guarded
                    value:
                      try:
                        body:
                          - let: call
                            value: { call: { procedure: dispatch, arguments: { path: child.yaml } } }
                          - set: got
                            value: called
                        catch:
                          - set: got
                            value: caught
                result: { ref: got }
                """,
                "child.yaml": """
                parameters: [ tag: String ]
                returns: String
                result: { ref: tag }
                """
            ],
            policy: ["cli:parent.yaml": ["parent.yaml", "child.yaml"]]
        )
        let workflow = try await harness.reader.workflow(at: "parent.yaml")
        
        // When
        let result = try await harness.dispatch(workflow)
        
        // Then
        #expect(result.failure?.kind == .fault)
        #expect(result.failure?.object.type == "ChildRunFaulted")
        #expect(result.failure?.object.message.contains("InputValidationError") == true)
    }
    
    @Test("when policy blocks it, dispatch fails and is not swallowed even by catch")
    func policyDenialPunchesThroughCatch() async throws {
        // Given
        let harness = try makeRunner(
            workflows: [
                "parent.yaml": """
                body:
                  - var: absorbed
                    type: String
                    value: ""
                  - let: call
                    value:
                      try:
                        body:
                          - value: { call: { procedure: dispatch, arguments: { path: child.yaml } } }
                        catch:
                          - set: absorbed
                            value: swallowed
                """,
                "child.yaml": """
                returns: String
                result: ok
                """
            ],
            policy: ["cli:parent.yaml": ["parent.yaml"]]
        )
        let workflow = try await harness.reader.workflow(at: "parent.yaml")
        
        // When
        let result = try await harness.dispatch(workflow)
        
        // Then
        #expect(result.failure?.kind == .fault)
    }
    
    @Test("a child's work failure can be swallowed by the parent's catch")
    func childWorkFailureAbsorbedByParentCatch() async throws {
        // Given
        let harness = try makeRunner(
            workflows: [
                "parent.yaml": """
                returns: "Dictionary<String, Any>"
                body:
                  - var: got
                    type: String
                    value: ""
                  - let: call
                    value:
                      try:
                        body:
                          - value: { call: { procedure: dispatch, arguments: { path: boom.yaml } } }
                        catch:
                          - set: got
                            value: rescued
                result: { dictionary: [ [got, { ref: got }] ] }
                """,
                "boom.yaml": """
                failing: [aborted]
                body:
                  - value: { abort: "child gave up" }
                """
            ],
            policy: ["cli:parent.yaml": ["parent.yaml", "boom.yaml"]]
        )
        let workflow = try await harness.reader.workflow(at: "parent.yaml")
        
        // When
        let result = try await harness.dispatch(workflow)
        
        // Then
        #expect(result.failure == nil)
        #expect(result.output == ["got": "rescued"])
    }
    
    @Test("run framing events are published, started/completed for parent and child alike")
    func runLevelEventsPublishedForParentAndChild() async throws {
        // Given
        let harness = try makeRunner(
            workflows: [
                "parent.yaml": """
                failing: [child_run_failed, timeout]
                body:
                  - value: { call: { procedure: dispatch, arguments: { path: child.yaml } } }
                """,
                "child.yaml": """
                returns: "Dictionary<String, Any>"
                result: { dictionary: [ [said, ok] ] }
                """
            ],
            policy: ["cli:parent.yaml": ["parent.yaml", "child.yaml"]]
        )
        let (_, stream) = await harness.eventBus.subscribe()
        let workflow = try await harness.reader.workflow(at: "parent.yaml")
        
        // When
        let result = try await harness.dispatch(workflow)
        
        // Then
        #expect(result.failure == nil)
        var seen: [String] = []
        for await event in stream {
            seen.append("\(event.workflowName):\(event.kind)")
            if event.workflowName == "parent.yaml" && [.workflowCompleted, .workflowFailed].contains(event.kind) { break }
        }
        #expect(seen.contains("parent.yaml:workflowStarted"))
        #expect(seen.contains("child.yaml:workflowStarted"))
        #expect(seen.contains("child.yaml:workflowCompleted"))
    }
    
    @Test(
        "workflow.completed carries the value the run returned in its output, null included",
        arguments: [
            ("returns: \"Dictionary<String, Int>\"\nresult: { dictionary: [ [a, 1] ] }", ["a": 1]),
            ("returns: \"String?\"\nresult: null", .null)
        ] as [(String, JSONValue)]
    )
    func completedEventCarriesTheOutput(source: String, expected: JSONValue) async throws {
        // Given
        let harness = try makeRunner(workflows: ["plain.yaml": source])
        let (_, stream) = await harness.eventBus.subscribe()
        let workflow = try await harness.reader.workflow(at: "plain.yaml")
        
        // When
        _ = try await harness.dispatch(workflow)
        
        // Then
        var completed: WorkflowEvent?
        for await event in stream where event.kind == .workflowCompleted {
            completed = event
            break
        }
        let sut = try #require(completed)
        #expect(sut.fields["output"] == expected)
    }
    
    @Test(
        "workflow.completed previews the JSON its output holds, null included",
        arguments: [
            ("returns: String\nresult: hello", "hello", 5),
            ("returns: \"Dictionary<String, Int>\"\nresult: { dictionary: [ [a, 1] ] }", #"{"a":1}"#, 7),
            ("returns: \"String?\"\nresult: null", "null", 4)
        ] as [(String, String, Int)]
    )
    func completedEventPreviewsTheOutput(source: String, preview: String, length: Int) async throws {
        // Given
        let harness = try makeRunner(workflows: ["plain.yaml": source])
        let (_, stream) = await harness.eventBus.subscribe()
        let workflow = try await harness.reader.workflow(at: "plain.yaml")
        
        // When
        _ = try await harness.dispatch(workflow)
        
        // Then
        var completed: WorkflowEvent?
        for await event in stream where event.kind == .workflowCompleted {
            completed = event
            break
        }
        let sut = try #require(completed)
        #expect(sut.fields["output_preview"] == .string(preview))
        #expect(sut.fields["output_len"] == .int(length))
    }
    
    @Test("parallel pieces do not inherit the outer agent session")
    func parallelChildrenDoNotInheritAgentSession() async throws {
        // Given
        let harness = try makeRunner(workflows: [
            "fan.yaml": """
            failing: anything
            body:
              - value:
                  call:
                    procedure: invoke
                    arguments:
                      model: claude
                      body:
                        closure:
                          returns: "Dictionary<String, String>"
                          result:
                            call:
                              procedure: Standard.Concurrent.allKeyed
                              arguments:
                                - dictionary:
                                    - [t1, { closure: { returns: String, result: { agent: hello } } }]
            """
        ])
        let workflow = try await harness.reader.workflow(at: "fan.yaml")
        
        // When
        let result = try await harness.dispatch(workflow)
        
        // Then: the fan-out severed the session, so the piece's agent turn has none
        #expect(result.failure?.object.message.contains("no active agent session") == true)
    }
    
    @Test("directly driven runs are also registered in the pool, so cancellation reaches them")
    func directRunRegistersInPoolForCancel() async throws {
        // Given
        let harness = try makeRunner(workflows: [
            "slow.yaml": """
            failing: [nonzero_exit, timeout]
            body:
              - value: { call: { procedure: shell, arguments: { command: ["/bin/sleep", "10"] } } }
            """
        ])
        let workflow = try await harness.reader.workflow(at: "slow.yaml")
        let started = ContinuousClock.now
        let harnessLocal = harness
        let task = Task {
            try await harnessLocal.dispatch(
                workflow,
                runID: "wf-cancelme"
            )
        }
        
        // When
        try await Task.sleep(for: .milliseconds(300))
        _ = await harness.pool.cancel(runID: "wf-cancelme")
        let result = try await task.value
        
        // Then
        #expect(result.failure?.kind == .cancelled)
        #expect(result.failure?.object.type == "RunCancelled")
        #expect(ContinuousClock.now - started < .seconds(8))
    }
    
    @Test("a run whose task is cancelled reports RunCancelled")
    func taskCancelledRunReportsRunCancelled() async throws {
        // Given
        let harness = try makeRunner(
            workflows: [
                "ask.yaml": """
                returns: "Dictionary<String, Any>"
                failing: anything
                body:
                  - let: reply
                    value:
                      call:
                        procedure: invoke
                        arguments: { model: claude, body: { closure: { returns: String, result: { agent: hello } } } }
                result: { dictionary: [ [reply, { ref: reply }] ] }
                """
            ],
            backend: SleepingBackend()
        )
        let workflow = try await harness.reader.workflow(at: "ask.yaml")
        let started = ContinuousClock.now
        let harnessLocal = harness
        let task = Task {
            try await harnessLocal.dispatch(
                workflow,
                runID: "wf-task-cancelled"
            )
        }
        
        // When
        try await Task.sleep(for: .milliseconds(300))
        task.cancel()
        let result = try await task.value
        
        // Then
        #expect(result.failure?.kind == .cancelled)
        #expect(result.failure?.object.type == "RunCancelled")
        #expect(ContinuousClock.now - started < .seconds(8))
    }
    
    @Test("an invoke still running past its timeout fails with timeout")
    func invokePastItsTimeoutFails() async throws {
        // Given
        let harness = try makeRunner(
            workflows: [
                "late.yaml": """
                failing: anything
                body:
                  - value:
                      call:
                        procedure: invoke
                        arguments: { model: claude, timeout: 0.05, body: { closure: { returns: String, result: { agent: hi } } } }
                """
            ],
            backend: SleepingBackend()
        )
        let workflow = try await harness.reader.workflow(at: "late.yaml")
        let started = ContinuousClock.now
        
        // When
        let result = try await harness.dispatch(workflow)
        
        // Then
        #expect(result.failure?.object.type == "timeout")
        #expect(ContinuousClock.now - started < .seconds(8))
    }
    
    @Test("an invoke's timeout counts its wait for a held session, and it leaves the line")
    func invokeTimeoutCountsTheWaitForAHeldSession() async throws {
        // Given
        let sessions = SessionStore(directory: try temporary.make("sessions"))
        let name = try SessionName("kept")
        let recorder = AgentRecorder()
        let harness = try makeRunner(
            workflows: [
                "waits.yaml": """
                failing: anything
                body:
                  - value:
                      call:
                        procedure: invoke
                        arguments: { model: claude, session: { case: { named: { name: kept } } }, timeout: 0.05, body: { closure: { returns: String, result: { agent: hi } } } }
                """
            ],
            backend: recorder,
            sessions: sessions
        )
        let workflow = try await harness.reader.workflow(at: "waits.yaml")
        
        try await sessions.write(
            SessionRecord(
                provider: "claude",
                handle: .null,
                model: nil,
                permission: nil,
                createdAt: "2026-12-24T09:00:00Z",
                usedAt: "2026-12-24T09:00:00Z",
                turns: 1,
                compact: .automatic,
                compactMode: .automatic
            ),
            for: name
        )
        try await sessions.acquire(name, as: .hold(pid: 42, command: "claude"))
        
        // When
        let result = try await harness.dispatch(workflow)
        
        // Then
        #expect(result.failure?.object.type == "timeout")
        #expect(try await sessions.entry(name).waiting == 0)
        #expect(recorder.invocations.elements.isEmpty)
        
        await sessions.release(name)
    }
    
    @Test("a run that meets Swift's CancellationError reports RunCancelled")
    func cancellationErrorReportsRunCancelled() async throws {
        // Given
        let harness = try makeRunner(
            workflows: [
                "ask.yaml": """
                returns: "Dictionary<String, Any>"
                failing: anything
                body:
                  - let: reply
                    value:
                      call:
                        procedure: invoke
                        arguments: { model: claude, body: { closure: { returns: String, result: { agent: hello } } } }
                result: { dictionary: [ [reply, { ref: reply }] ] }
                """
            ],
            backend: CancelledBackend()
        )
        let workflow = try await harness.reader.workflow(at: "ask.yaml")
        
        // When
        let result = try await harness.dispatch(workflow)
        
        // Then
        #expect(result.failure?.kind == .cancelled)
        #expect(result.failure?.object.type == "RunCancelled")
    }
    
    @Test("a cancelled run reports RunCancelled though what it ran fails of the cancelling first")
    func failureOfTheCancellingReportsRunCancelled() async throws {
        // Given
        let (begins, began) = AsyncStream<Void>.makeStream()
        let harness = try makeRunner(
            workflows: [
                "ask.yaml": """
                failing: anything
                body:
                  - value:
                      call:
                        procedure: invoke
                        arguments: { model: claude, body: { closure: { returns: String, result: { agent: hello } } } }
                """
            ],
            backend: SignalledBackend(began: began)
        )
        let workflow = try await harness.reader.workflow(at: "ask.yaml")
        var begun = begins.makeAsyncIterator()
        var types: [String: Int] = [:]
        
        // When: the cancel signal goes at the priority of whoever cancels, so a low one is
        // overtaken by the failure, and often enough to be seen in this many runs
        for _ in 0..<200 {
            let task = Task(priority: .high) { try await harness.dispatch(workflow) }
            
            await begun.next()
            Task.detached(priority: .background) { task.cancel() }
            types[try await task.value.failure?.object.type ?? "none", default: 0] += 1
        }
        
        // Then
        #expect(types == ["RunCancelled": 200])
    }
    
    @Test("for invoke, cwd null means unset, and an empty permission is an author error")
    func invokeNullCwdUnsetAndEmptyPermissionRejects() async throws {
        // Given
        let recorder = AgentRecorder()
        let harness = try makeRunner(
            workflows: [
                "nullcwd.yaml": """
                parameters: [ dir: String? ]
                failing: anything
                body:
                  - value:
                      call:
                        procedure: invoke
                        arguments: { model: claude, cwd: { ref: dir }, body: { closure: { returns: String, result: { agent: hi } } } }
                """,
                "emptypermission.yaml": """
                failing: anything
                body:
                  - value:
                      call:
                        procedure: invoke
                        arguments: { model: claude, permission: "", body: { closure: { returns: String, result: { agent: hi } } } }
                """
            ],
            backend: recorder
        )
        
        // When
        let nullcwd = try await harness.reader.workflow(at: "nullcwd.yaml")
        let nullResult = try await harness.dispatch(nullcwd)
        let emptypermission = try await harness.reader.workflow(at: "emptypermission.yaml")
        let emptyResult = try await harness.dispatch(emptypermission)
        
        // Then: null stays "unset" as-is, while an empty string is an explicit rejection
        #expect(nullResult.failure == nil)
        #expect(recorder.invocations.elements.first?.agent.workingDirectory == nil)
        #expect(emptyResult.failure?.object.type == "AgentValidationError")
    }
    
    @Test("for invoke, compact takes a case of Forge.Compaction, and a limit of no tokens is an author error")
    func invokeCompactTakesACaseAndRejectsAnEmptyLimit() async throws {
        // Given
        let harness = try makeRunner(
            workflows: [
                "limit.yaml": """
                failing: anything
                body:
                  - value:
                      call:
                        procedure: invoke
                        arguments: { model: claude, compact: { case: { limit: { tokens: 300000 } } }, body: { closure: { returns: String, result: { agent: hi } } } }
                """,
                "nothing.yaml": """
                failing: anything
                body:
                  - value:
                      call:
                        procedure: invoke
                        arguments: { model: claude, compact: { case: { limit: { tokens: 0 } } }, body: { closure: { returns: String, result: { agent: hi } } } }
                """
            ],
            backend: AgentRecorder()
        )
        
        // When
        let limit = try await harness.dispatch(try await harness.reader.workflow(at: "limit.yaml"))
        let nothing = try await harness.dispatch(try await harness.reader.workflow(at: "nothing.yaml"))
        
        // Then
        #expect(limit.failure == nil)
        #expect(nothing.failure?.object.message.contains("above 0 tokens") == true)
    }
    
    @Test("a run whose body has started is running, though it waits for its first slot")
    func aStartedRunIsRunningWithoutASlot() async throws {
        // Given
        let pool = WorkflowPool(maximumConcurrentSteps: 1)
        try await pool.register(
            runID: "holder", workflowName: "wf", rootID: "holder", origin: .rpc, principal: "t")
        try await pool.acquireStepSlot(runID: "holder")
        let sut = try makeRunner(
            workflows: [
                "waits.yaml": """
                failing: [nonzero_exit, timeout]
                body:
                  - let: s
                    value: { call: { procedure: shell, arguments: { command: [echo, hi] } } }
                """
            ],
            pool: pool
        )
        let workflow = try await sut.reader.workflow(at: "waits.yaml")
        
        // When
        let run = Task { try await sut.dispatch(workflow, runID: "waiter") }
        
        for _ in 0..<500 where await pool.queuedWaiters == 0 {
            try await Task.sleep(for: .milliseconds(10))
        }
        
        let info = await pool.snapshot().first { info in info.runID == "waiter" }
        await pool.releaseStepSlot(runID: "holder")
        _ = try await run.value
        
        // Then
        #expect(info?.state == .running)
        #expect(info?.startedAt != nil)
        #expect(info?.heldSlots == 0)
    }
    
    @Test("the step slot cap serializes concurrent shell execution")
    func stepSlotsSerializeShells() async throws {
        // Given
        let harness = try makeRunner(
            workflows: [
                "fanshell.yaml": """
                failing: [concurrent_failed]
                body:
                  - value:
                      call:
                        procedure: Standard.Concurrent.allKeyed
                        arguments:
                          - dictionary:
                              - [a, { closure: { returns: String, result: { call: { procedure: shell, arguments: { command: ["/bin/sleep", "0.2"] } } } } }]
                              - [b, { closure: { returns: String, result: { call: { procedure: shell, arguments: { command: ["/bin/sleep", "0.2"] } } } } }]
                """
            ],
            pool: WorkflowPool(maximumConcurrentSteps: 1, maximumActiveRuns: Int.max)
        )
        let workflow = try await harness.reader.workflow(at: "fanshell.yaml")
        let started = ContinuousClock.now
        
        // When
        let result = try await harness.dispatch(workflow)
        
        // Then
        #expect(result.failure == nil)
        #expect(
            ContinuousClock.now - started >= .milliseconds(350),
            "with one slot, the two shells must run serially"
        )
    }
    
    @Test("a turn_end handler reads what each call's tool_end returned and the agent was handed, and what went unread")
    func turnEndReadsTheAddedContextAndTheUnread() async throws {
        // Given
        let sut = try makeRunner(
            workflows: [
                "reads.yaml": """
                returns: "Dictionary<String, Any>"
                failing: anything
                body:
                  - var: tools
                    type: "Array<Forge.ToolCall>"
                    value: []
                  - var: unread
                    type: "Array<String>"
                    value: []
                  - let: said
                    value:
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
                                turn_end:
                                  closure:
                                    parameters: [ turn: Forge.Turn ]
                                    body:
                                      - { set: tools, value: { ref: turn.tools } }
                                      - { set: unread, value: { ref: turn.unread } }
                          body: { closure: { returns: String, result: { agent: it } } }
                result: { dictionary: { tools: { ref: tools }, unread: { ref: unread } } }
                """
            ],
            backend: CallingBackend()
        )
        
        // When
        let result = try await sut.dispatch(try await sut.reader.workflow(at: "reads.yaml"))
        
        // Then
        #expect(result.failure == nil)
        #expect(
            result.output?["tools"]?.arrayValue?.map { call in call["added_context"] } == ["after it ran", .null]
        )
        #expect(result.output?["unread"] == ["after it left"])
    }
    
    @Test("a child dispatched from an invoke's body has that invoke around it: its session, joined, and its handlers")
    func dispatchedChildJoinsTheSessionAroundIt() async throws {
        // Given
        let backend = CallingBackend()
        let joining = { (name: String, session: String) in
            """
            returns: String
            failing: anything
            result:
              call:
                procedure: invoke
                arguments:
                  \(session)
                  on:
                    call:
                      procedure: events
                      arguments:
                        tool_end:
                          closure:
                            parameters: [ use: Forge.ToolUse, outcome: Forge.ToolOutcome ]
                            result: child
                  body: { closure: { returns: String, result: { agent: \(name) } } }
            """
        }
        let sut = try makeRunner(
            workflows: [
                "parent.yaml": """
                failing: anything
                body:
                  - value:
                      call:
                        procedure: invoke
                        arguments:
                          model: claude
                          session: { case: { named: { name: held } } }
                          on:
                            call:
                              procedure: events
                              arguments:
                                tool_start:
                                  closure:
                                    parameters: [ use: Forge.ToolUse ]
                                    returns: Forge.ToolDecision?
                                    result: { case: { deny: { reason: not here } } }
                                tool_end:
                                  closure:
                                    parameters: [ use: Forge.ToolUse, outcome: Forge.ToolOutcome ]
                                    result: parent
                          body:
                            closure:
                              body:
                                - let: shared
                                  value: { call: { procedure: dispatch, arguments: { path: shared.yaml } } }
                                - let: named
                                  value: { call: { procedure: dispatch, arguments: { path: named.yaml } } }
                                - let: bare
                                  value: { call: { procedure: dispatch, arguments: { path: bare.yaml } } }
                                - let: own
                                  value: { call: { procedure: dispatch, arguments: { path: own.yaml } } }
                                - let: last
                                  value: { agent: last }
                """,
                "shared.yaml": joining("shared", "session: { case: shared }"),
                "named.yaml": joining("named", "session: { case: { named: { name: held } } }"),
                "own.yaml": joining("own", "model: claude"),
                "bare.yaml": """
                returns: String
                failing: anything
                result: { agent: bare }
                """
            ],
            backend: backend
        )
        
        // When
        let result = try await sut.dispatch(try await sut.reader.workflow(at: "parent.yaml"))
        
        // Then
        let turns = backend.turns.elements
        let denied = ToolDecision.deny(reason: "not here")
        let held = turns.last?.session
        
        #expect(result.failure == nil)
        #expect(turns.map(\.prompt) == ["shared", "named", "bare", "own", "last"])
        #expect(turns.map { turn in turn.session == held } == [true, true, true, false, true])
        #expect(turns.map(\.decision) == [denied, denied, denied, nil, denied])
        #expect(turns.map(\.context) == ["parent\n\nchild", "parent\n\nchild", "parent", "child", "parent"])
    }
    
    // MARK: - Public
    // MARK: - Private
    private func makeRunner(
        workflows sources: [String: String],
        policy: [String: [String]] = ["*": ["*"]],
        backend: (any Backend)? = nil,
        sessions: SessionStore? = nil,
        pool: WorkflowPool? = nil
    ) throws -> Harness {
        let directory = try temporary.make("workflows")
        
        for (path, yaml) in sources {
            // A source writing its own procedures is a whole file.
            try (yaml.contains("procedures:") ? yaml : workflowFile(yaml)).write(
                to: directory.appendingPathComponent(path),
                atomically: true,
                encoding: .utf8
            )
        }
        
        let reader = try WorkflowReader(directory: directory)
        let eventBus = WorkflowEventBus()
        let poolLocal = pool
            ?? WorkflowPool(maximumConcurrentSteps: Int.max, maximumActiveRuns: Int.max)
        let runner = WorkflowRunner(
            workflows: reader,
            eventBus: eventBus,
            policyStore: PolicyStore(seed: policy),
            pool: poolLocal,
            workRegistry: WorkRegistry(),
            tokenAuthority: TokenAuthority(),
            capabilities: CapabilitySet(
                shell: ShellExecutor(),
                agent: AgentService(backend: backend ?? EchoBackend(), sessions: sessions),
                resources: ResourceReader(workingDirectory: WorkingDirectory(directory: nil)),
                services: ServiceMessenger(serviceBus: ServiceBus(), workRegistry: WorkRegistry())
            )
        )
        
        return Harness(runner: runner, reader: reader, eventBus: eventBus, pool: poolLocal)
    }
}
