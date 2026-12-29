//
//  DispatchStreamTests.swift
//  ForgeTests
//
//  Created by JSilver on 8/8/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("DispatchStream Tests")
struct DispatchStreamTests {
    private actor CollectingSink: EventSink {
        private var collected: [JSONValue] = []
        func emit(_ frame: JSONValue) async { collected.append(frame) }
        func snapshot() -> [JSONValue] { collected }
    }
    
    /// Notes, as it is told of a run, whether the run is in the pool.
    private actor PoolCheckingSink: EventSink {
        // MARK: - Property
        private(set) var namedRuns: [Bool] = []
        
        private let pool: WorkflowPool
        
        // MARK: - Initializer
        init(pool: WorkflowPool) {
            self.pool = pool
        }
        
        // MARK: - Lifecycle
        func emit(_ frame: JSONValue) async {
            guard let runID = frame["result"]?["run_id"]?.stringValue, frame["kind"] == nil else { return }
            
            namedRuns.append(await pool.snapshot().contains { run in run.runID == runID })
        }
        
        // MARK: - Public
        // MARK: - Private
    }
    
    /// A reader that takes nothing until it is let to.
    private actor StalledSink: EventSink {
        // MARK: - Property
        private(set) var frames: [JSONValue] = []
        
        private var isStalled = true
        private var waiters: [CheckedContinuation<Void, Never>] = []
        
        // MARK: - Initializer
        // MARK: - Lifecycle
        func emit(_ frame: JSONValue) async {
            if isStalled { await withCheckedContinuation { waiter in waiters.append(waiter) } }
            
            frames.append(frame)
        }
        
        // MARK: - Public
        func resume() {
            isStalled = false
            
            for waiter in waiters { waiter.resume() }
            
            waiters = []
        }
        
        // MARK: - Private
    }
    
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("Streams events then emits a terminal result at the end")
    func streamsEventsThenTerminalResult() async throws {
        // Given
        let (method, authority, _) = try makeMethod()
        let token = authority.mint(TokenClaims(principal: "system:rpc"))
        let sink = CollectingSink()
        let specJSON: [String: JSONValue] = [
            "failing": ["nonzero_exit", "timeout"],
            "body": [
                ["let": "one", "value": ["call": ["procedure": "shell", "arguments": ["command": ["/bin/echo", "a"]]]]],
                ["let": "two", "value": ["call": ["procedure": "shell", "arguments": ["command": ["/bin/echo", "b"]]]]]
            ],
            "returns": "Dictionary<String, Any>",
            "result": ["dictionary": [["v", ["ref": "two"]]]]
        ]
        
        // When
        try await method.handle(RPCRequest(
            id: "r-stream",
            method: "workflow.dispatch_stream",
            params: ["token": .string(token), "spec": .object(specJSON)]
        ), claims: try #require(authority.verify(token)), sink: sink)
        let lines = await sink.snapshot()
        
        // Then
        #expect(lines.count >= 3, "At least 3 lines: ack + events + terminal")
        let ack = lines[0]
        #expect(ack["id"]?.stringValue == "r-stream")
        let ackResult = try #require(ack["result"]?.objectValue)
        #expect(ackResult["status"]?.stringValue == "streaming")
        let runID = try #require(ackResult["run_id"]?.stringValue)
        let events = lines.dropFirst().dropLast()
        for error in events {
            #expect(error["kind"]?.stringValue == "workflow.event")
            #expect(error["run_id"]?.stringValue == runID)
        }
        
        let eventKinds = events.compactMap { event in event["event"]?.stringValue }
        #expect(eventKinds.contains("workflow.started"))
        #expect(eventKinds.contains("step.started"))
        #expect(eventKinds.contains("step.completed"))
        #expect(eventKinds.contains("workflow.completed"))
        let stepStarts = events.filter { event in (event["event"]?.stringValue) == "step.started" }
        .compactMap { line in line["step"]?.stringValue }
        #expect(stepStarts == ["one", "two"], "\(stepStarts)")
        let terminal = try #require(lines.last)
        #expect(terminal["kind"]?.stringValue == "workflow.result")
        let result = try #require(terminal["result"]?.objectValue)
        #expect(result["status"]?.stringValue == "ok")
        #expect(result["run_id"]?.stringValue == runID)
        #expect((result["output"]?.objectValue)?["v"] != nil)
    }
    
    @Test("Policy denial throws before the ack")
    func policyDenialThrowsBeforeAck() async throws {
        // Given
        let (method, authority, _) = try makeMethod(policySeed: ["system:other": ["*"]])
        let token = authority.mint(TokenClaims(principal: "system:rpc"))
        let sink = CollectingSink()
        let specJSON: [String: JSONValue] = [
            "failing": ["nonzero_exit", "timeout"],
            "body": [["let": "x", "value": ["call": ["procedure": "shell", "arguments": ["command": ["/bin/echo", "nope"]]]]]]
        ]
        
        // When
        do {
            try await method.handle(RPCRequest(
                id: "r-denied",
                method: "workflow.dispatch_stream",
                params: ["token": .string(token), "spec": .object(specJSON)]
            ), claims: try #require(authority.verify(token)), sink: sink)
            
            // Then
            Issue.record("Policy denial should throw")
        } catch {
            #expect(String(describing: error).contains("not allowed"))
        }
        
        let lines = await sink.snapshot()
        #expect(lines.isEmpty, "No stream lines should be emitted on denial: \(lines)")
    }
    
    @Test("A run ends though its reader takes not even the first line")
    func runEndsBeforeItsFirstLineIsRead() async throws {
        // Given
        let (sut, _, _) = try makeMethod()
        let pool = await sut.dispatchMethod.runner.pool
        let watch = await pool.watch(within: nil)
        let sink = StalledSink()
        let request = RPCRequest(
            id: "r-stalled",
            method: "workflow.dispatch_stream",
            params: ["spec": ["returns": "Int", "result": 1]]
        )
        
        // When
        let stream = Task {
            try await sut.handle(request, claims: TokenClaims(principal: "system:rpc"), sink: sink)
        }
        var isEnded = false
        
        for await _ in watch.changes {
            while let run = await pool.nextChange(of: watch.id) { isEnded = run.isEnded }
            
            if isEnded { break }
        }
        
        // Then
        #expect(isEnded)
        #expect(await sink.frames.isEmpty)
        
        await sink.resume()
        try await stream.value
        #expect(await sink.frames.first?["id"] == "r-stalled")
        #expect(await sink.frames.last?["kind"] == "workflow.result")
    }
    
    @Test("The run a stream's first line names is in the pool by then")
    func namedRunIsInThePool() async throws {
        // Given
        let (sut, _, _) = try makeMethod()
        let pool = await sut.dispatchMethod.runner.pool
        let sink = PoolCheckingSink(pool: pool)
        
        // When
        for _ in 0..<20 {
            try await sut.handle(
                RPCRequest(
                    id: "r-named",
                    method: "workflow.dispatch_stream",
                    params: ["spec": ["returns": "Int", "result": 1]]
                ),
                claims: TokenClaims(principal: "system:rpc"),
                sink: sink
            )
        }
        
        // Then
        #expect(await sink.namedRuns == Array(repeating: true, count: 20))
        #expect(await pool.snapshot().isEmpty)
    }
    
    @Test("Filters out foreign-node events even under the same root")
    func sameRootForeignNodeEventsFiltered() async throws {
        // Given
        let (method, authority, bus) = try makeMethod()
        let token = authority.mint(TokenClaims(principal: "system:rpc"))
        let sink = CollectingSink()
        let specJSON: [String: JSONValue] = [
            "failing": ["nonzero_exit", "timeout"],
            "body": [["let": "slow", "value": ["call": ["procedure": "shell", "arguments": ["command": ["/bin/sleep", "0.3"]]]]]]
        ]
        
        // When
        let handleTask = Task {
            try await method.handle(RPCRequest(
                id: "r-subtree",
                method: "workflow.dispatch_stream",
                params: ["token": .string(token), "spec": .object(specJSON)]
            ), claims: try #require(authority.verify(token)), sink: sink)
        }
        
        var runID: String?
        for _ in 0..<100 {
            if let ack = (await sink.snapshot()).first,
            let payload = ack["result"]?.objectValue,
            let identifier = payload["run_id"]?.stringValue {
                runID = identifier
                break
            }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        
        // Then
        let rootID = try #require(runID)
        await bus.publish(WorkflowEvent(
            kind: .stepStarted, runID: "intruder-run", workflowName: "intruder",
            stepID: "evil", rootID: rootID, parentRunID: "someone-elses-run"))
        await bus.publish(WorkflowEvent(
            kind: .workflowStarted, runID: "child-run", workflowName: "child",
            rootID: rootID, parentRunID: rootID))
        await bus.publish(WorkflowEvent(
            kind: .stepStarted, runID: "grandchild-run", workflowName: "grandchild",
            stepID: "gs", rootID: rootID, parentRunID: "child-run"))
        try await handleTask.value
        let lines = await sink.snapshot()
        let leaked = lines.filter { line in (line["run_id"]?.stringValue) == "intruder-run" }
        #expect(leaked.isEmpty, "Events from outside the subtree leaked despite sharing the root: \(leaked)")
        let relayedIDs = Set(lines.compactMap { line in line["run_id"]?.stringValue })
        #expect(relayedIDs.contains("child-run"), "Child run events should flow through: \(relayedIDs)")
        #expect(relayedIDs.contains("grandchild-run"), "Grandchild runs should flow through the chain too: \(relayedIDs)")
        let ownKinds = lines.compactMap { line in line["event"]?.stringValue }
        #expect(ownKinds.contains("workflow.completed"), "The run's own events should flow through: \(ownKinds)")
    }
    
    @Test("Unawaited runs are computed from the async edge")
    func unawaitedComputedFromAsyncEdge() async throws {
        // Given
        let (method, authority, bus) = try makeMethod()
        let token = authority.mint(TokenClaims(principal: "system:rpc"))
        let sink = CollectingSink()
        let specJSON: [String: JSONValue] = [
            "failing": ["nonzero_exit", "timeout"],
            "body": [["let": "slow", "value": ["call": ["procedure": "shell", "arguments": ["command": ["/bin/sleep", "0.3"]]]]]]
        ]
        
        // When
        let handleTask = Task {
            try await method.handle(RPCRequest(
                id: "r-detached",
                method: "workflow.dispatch_stream",
                params: ["token": .string(token), "spec": .object(specJSON)]
            ), claims: try #require(authority.verify(token)), sink: sink)
        }
        
        var runID: String?
        for _ in 0..<100 {
            if let ack = (await sink.snapshot()).first,
            let payload = ack["result"]?.objectValue,
            let identifier = payload["run_id"]?.stringValue {
                runID = identifier
                break
            }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        
        // Then
        let rootID = try #require(runID)
        await bus.publish(WorkflowEvent(
            kind: .workflowStarted, runID: "job-run", workflowName: "worker",
            rootID: rootID, parentRunID: rootID, asyncDispatch: true))
        await bus.publish(WorkflowEvent(
            kind: .stepStarted, runID: "job-child", workflowName: "bot-invoke",
            stepID: "boot", rootID: rootID, parentRunID: "job-run"))
        await bus.publish(WorkflowEvent(
            kind: .workflowStarted, runID: "sync-child", workflowName: "capture",
            rootID: rootID, parentRunID: rootID))
        try await handleTask.value
        let lines = await sink.snapshot()
        func unawaitedFlag(_ id: String) -> Bool? {
            lines.first { line in (line["run_id"]?.stringValue) == id }?["unawaited"]?.boolValue
        }
        #expect(lines.first { line in (line["run_id"]?.stringValue) == "job-run" } != nil, "Unawaited children are still in the lineage subtree, and the relay does not filter them")
        #expect(unawaitedFlag("job-run") == true, "Run that crossed an async edge")
        #expect(unawaitedFlag("job-child") == true, "The root does not wait for sync grandchildren below it either")
        #expect(unawaitedFlag("sync-child") == nil, "The root waits for sync children, so no flag")
        #expect(unawaitedFlag(rootID) == nil, "The root itself is not unawaited")
    }
    
    @Test("Async dispatch marks the run as async")
    func asyncDispatchMarksRunAsync() async throws {
        // Given
        let reader = try WorkflowReader(directory: nil)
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
                agent: AgentService(backend: StubBackend("noop")),
                resources: ResourceReader(workingDirectory: WorkingDirectory(directory: nil)),
                services: ServiceMessenger(serviceBus: ServiceBus(), workRegistry: WorkRegistry())
            ))
        let dispatchMethod = WorkflowDispatchMethod(runner: runner, workflows: reader,
            workRegistry: registry)
        let (_, stream) = await bus.subscribe()
        let token = authority.mint(TokenClaims(principal: "system:rpc"))
        let specJSON: [String: JSONValue] = [
            "failing": ["nonzero_exit", "timeout"],
            "body": [["let": "one", "value": ["call": ["procedure": "shell", "arguments": ["command": ["/bin/echo", "a"]]]]]]
        ]
        
        // When
        let ack = try await dispatchMethod.handle(RPCRequest(
            id: "r-async", method: "workflow.dispatch",
            params: ["token": .string(token), "spec": .object(specJSON), "async": true]
        ), claims: try #require(authority.verify(token)))
        
        // Then
        #expect(ack["status"]?.stringValue == "running")
        var sawCompleted = false
        for await event in stream {
            #expect(event.asyncDispatch, "Events from an async run should carry that fact: \(event.kind)")
            if event.kind == .workflowCompleted {
                sawCompleted = true
                break
            }
        }
        #expect(sawCompleted)
    }
    
    @Test("A failed run emits a failed terminal event")
    func failedRunEmitsFailedTerminal() async throws {
        // Given
        let (method, authority, _) = try makeMethod()
        let token = authority.mint(TokenClaims(principal: "system:rpc"))
        let sink = CollectingSink()
        let specJSON: [String: JSONValue] = [
            "failing": ["nonzero_exit", "timeout"],
            "body": [["let": "boom", "value": ["call": ["procedure": "shell", "arguments": ["command": ["/usr/bin/false"]]]]]]
        ]
        
        // When
        try await method.handle(RPCRequest(
            id: "r-fail",
            method: "workflow.dispatch_stream",
            params: ["token": .string(token), "spec": .object(specJSON)]
        ), claims: try #require(authority.verify(token)), sink: sink)
        let lines = await sink.snapshot()
        
        // Then
        let terminal = try #require(lines.last)
        #expect(terminal["kind"]?.stringValue == "workflow.result")
        let result = try #require(terminal["result"]?.objectValue)
        #expect(result["status"]?.stringValue == "failed")
        #expect(result["error"] != nil)
        let eventKinds = lines.dropFirst().dropLast().compactMap { line in line["event"]?.stringValue }
        #expect(eventKinds.contains("step.failed") || eventKinds.contains("workflow.failed"), "Failure events should be carried on the stream: \(eventKinds)")
    }
    
    @Test("A stream past the run cap is refused, and nothing is answered as started")
    func streamPastTheCapIsRefused() async throws {
        // Given
        let reader = try WorkflowReader(directory: nil)
        let bus = WorkflowEventBus()
        let pool = WorkflowPool(maximumConcurrentSteps: Int.max, maximumActiveRuns: 1)
        try await pool.register(runID: "occupier", workflowName: "other", rootID: "occupier",
            origin: .rpc, principal: "t")
        let authority = TokenAuthority()
        let registry = WorkRegistry()
        let runner = WorkflowRunner(
            workflows: reader,
            eventBus: bus,
            policyStore: PolicyStore(seed: ["*": ["*"]]),
            pool: pool,
            workRegistry: registry,
            tokenAuthority: authority,
            capabilities: CapabilitySet(
                shell: ShellExecutor(),
                agent: AgentService(backend: StubBackend("stub")),
                resources: ResourceReader(workingDirectory: WorkingDirectory(directory: nil)),
                services: ServiceMessenger(serviceBus: ServiceBus(), workRegistry: WorkRegistry())
            ))
        let dispatchMethod = WorkflowDispatchMethod(runner: runner, workflows: reader,
            workRegistry: registry)
        let method = WorkflowDispatchStreamMethod(dispatchMethod: dispatchMethod, eventBus: bus)
        let token = authority.mint(TokenClaims(principal: "system:rpc"))
        let sink = CollectingSink()
        
        // When, Then
        await #expect(throws: RunCapExceeded.self) {
            try await method.handle(
                RPCRequest(
                    id: "r-cap",
                    method: "workflow.dispatch_stream",
                    params: ["token": .string(token), "spec": ["returns": "Int", "result": 1]]
                ),
                claims: try #require(authority.verify(token)),
                sink: sink
            )
        }
        #expect(await sink.snapshot().isEmpty)
    }
    
    @Test("A reader that stops reading is cut off with no result, and the run goes on to its end")
    func stalledReaderIsCutOff() async throws {
        // Given
        let limit = 256 * 1_024
        let (method, authority, bus) = try makeMethod(limit: limit)
        let pool = await method.dispatchMethod.runner.pool
        let sut = ServedConnection(
            router: RPCRouter(
                methods: [
                    RPCMethod("workflow.dispatch_stream", .streaming(.token) { request, claims, sink in
                        try await method.handle(request, claims: claims, sink: sink)
                    })
                ],
                authority: authority
            )
        )
        let step: JSONValue = ["value": ["shell": ["/bin/sh", "-c", "yes | head -c 65536"]]]
        let parameters: JSONValue = [
            "token": .string(authority.mint(TokenClaims(principal: "system:rpc"))),
            "spec": ["failing": ["nonzero_exit", "timeout"], "body": .array(Array(repeating: step, count: 40))]
        ]
        let request: JSONValue = ["id": "1", "method": "workflow.dispatch_stream", "params": parameters]
        
        // When
        sut.send(try request.text())
        
        let answer = try await sut.read()
        
        guard case let .line(line) = answer, let runID = line["result"]?["run_id"]?.stringValue else {
            Issue.record("the stream was not answered: \(answer)")
            
            return
        }
        
        let deadline = ContinuousClock.now + .seconds(20)
        
        while await pool.run(runID)?.isEnded != true, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        
        // Then
        #expect(await pool.run(runID)?.fields["status"] == "ok")
        #expect(await bus.subscriberCount == 0)
        
        var kinds: Set<String> = []
        var size = 0
        var reading = try await sut.read()
        
        while case let .line(event) = reading {
            kinds.insert(event["kind"]?.stringValue ?? "")
            size += try event.text().utf8.count
            reading = try await sut.read()
        }
        
        #expect(reading == .ended)
        #expect(kinds.isSubset(of: ["workflow.event"]))
        #expect(size < limit)
    }
    
    // MARK: - Public
    // MARK: - Private
    private func makeMethod(
        policySeed: [String: [String]] = ["*": ["*"]],
        limit: Int = WorkflowEventQueue.defaultLimit
    ) throws -> (WorkflowDispatchStreamMethod, TokenAuthority, WorkflowEventBus) {
        let reader = try WorkflowReader(directory: nil)
        let bus = WorkflowEventBus()
        let authority = TokenAuthority()
        let registry = WorkRegistry()
        let runner = WorkflowRunner(
            workflows: reader,
            eventBus: bus,
            policyStore: PolicyStore(seed: policySeed),
            pool: WorkflowPool(maximumConcurrentSteps: Int.max, maximumActiveRuns: Int.max),
            workRegistry: registry,
            tokenAuthority: authority,
            capabilities: CapabilitySet(
                shell: ShellExecutor(),
                agent: AgentService(backend: StubBackend("noop")),
                resources: ResourceReader(workingDirectory: WorkingDirectory(directory: nil)),
                services: ServiceMessenger(serviceBus: ServiceBus(), workRegistry: WorkRegistry())
            ))
        let dispatchMethod = WorkflowDispatchMethod(runner: runner, workflows: reader,
            workRegistry: registry)
        let method = WorkflowDispatchStreamMethod(dispatchMethod: dispatchMethod, eventBus: bus, limit: limit)
        
        return (method, authority, bus)
    }
}
