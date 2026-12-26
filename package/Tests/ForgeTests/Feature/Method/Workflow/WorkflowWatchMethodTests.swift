//
//  WorkflowWatchMethodTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/26/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("WorkflowWatchMethod Tests")
struct WorkflowWatchMethodTests {
    /// A reader that takes nothing until it is let to.
    private actor StalledReader: EventSink {
        // MARK: - Property
        private(set) var frames: [JSONValue] = []
        private(set) var isClosed = false
        
        private var isStalled = true
        
        // MARK: - Initializer
        // MARK: - Lifecycle
        func emit(_ frame: JSONValue) async {
            while isStalled { try? await Task.sleep(for: .milliseconds(5)) }
            
            frames.append(frame)
        }
        
        func close() async {
            isClosed = true
        }
        
        // MARK: - Public
        func resume() {
            isStalled = false
        }
        
        // MARK: - Private
    }
    
    // MARK: - Property
    private static let operatorClaims = TokenClaims(principal: "system:runner")
    
    private let pool = WorkflowPool(maximumConcurrentSteps: 4)
    
    // MARK: - Initializer
    // MARK: - Test
    @Test("The first line holds the runs that stand and the ones that ended, whoever started them")
    func acknowledgementHoldsTheRuns() async throws {
        // Given
        try await pool.register(
            runID: "nightly",
            workflowName: "clean.yaml",
            rootID: "nightly",
            origin: .schedule("night"),
            principal: "system:schedule:night"
        )
        await pool.markStarted(runID: "nightly")
        await pool.unregister(
            runID: "nightly",
            durationMs: 7,
            failure: ErrorObject(type: "timeout", message: "over", details: ["seconds": 1])
        )
        try await pool.register("waiting")
        
        // When
        let sink = StubService()
        let sut = watch(to: sink)
        let acknowledgement = try await sink.frame(0)
        sut.cancel()
        
        // Then
        let runs = try #require(acknowledgement["result"]?["runs"]?.arrayValue)
        #expect(acknowledgement["id"] == "w-1")
        #expect(runs.map { run in run["run_id"] } == ["nightly", "waiting"])
        var ended = try #require(runs[0].objectValue)
        #expect(ended.removeValue(forKey: "enqueued_at")?.intValue != nil)
        #expect(ended.removeValue(forKey: "started_at")?.intValue != nil)
        #expect(ended.removeValue(forKey: "ended_at")?.intValue != nil)
        #expect(ended == [
            "run_id": "nightly",
            "workflow_name": "clean.yaml",
            "state": "ended",
            "origin": ["kind": "schedule", "id": "night"],
            "principal": "system:schedule:night",
            "root_id": "nightly",
            "async": false,
            "duration_ms": 7,
            "status": "failed",
            "error": ["type": "timeout", "message": "over"]
        ])
    }
    
    @Test("A line with the whole row follows each change, and the watch of every run goes on past an end")
    func changesFollow() async throws {
        // Given
        let sink = StubService()
        let sut = watch(to: sink)
        _ = try await sink.frame(0)
        
        // When
        try await pool.register("r1")
        _ = try await sink.frame(1)
        await pool.markStarted(runID: "r1")
        _ = try await sink.frame(2)
        await pool.unregister(runID: "r1")
        _ = try await sink.frame(3)
        try await pool.register("r2")
        let next = try await sink.frame(4)
        
        // Then
        let lines = Array(sink.frames[1...3])
        #expect(lines.map { line in line["kind"] } == ["workflow.run", "workflow.run", "workflow.run"])
        #expect(lines.map { line in line["run"]?["state"] } == ["queued", "running", "ended"])
        #expect(lines.last == ["kind": "workflow.run", "run": .object(try #require(await pool.run("r1")).fields)])
        #expect(next["run"]?["run_id"] == "r2")
        
        sut.cancel()
        try await sut.value
    }
    
    @Test("With a run id only that run and the ones below it are told of, and nothing follows its end")
    func targetIsFollowedToItsEnd() async throws {
        // Given
        try await pool.register("top")
        try await pool.register("target", under: "top")
        try await pool.register("sibling", under: "top")
        let sink = StubService()
        let sut = watch("target", to: sink)
        _ = try await sink.frame(0)
        
        // When
        try await pool.register("child", under: "target")
        _ = try await sink.frame(1)
        try await pool.register("job", under: "target", mode: .unawaited)
        _ = try await sink.frame(2)
        await pool.unregister(runID: "sibling")
        await pool.unregister(runID: "child")
        await pool.unregister(runID: "target")
        try await sut.value
        await pool.unregister(runID: "job")
        
        // Then
        let runs = sink.frames.dropFirst().map { line in line["run"] }
        #expect(sink.frames.first?["result"]?["runs"]?.arrayValue?.map { run in run["run_id"] } == ["target"])
        #expect(runs.map { run in run?["run_id"] } == ["child", "job", "child", "target"])
        #expect(runs.last??["state"] == "ended")
    }
    
    @Test("A run that has ended is answered with its row and nothing after it")
    func endedTargetIsOneLine() async throws {
        // Given
        try await pool.register("r1")
        await pool.unregister(runID: "r1")
        let sink = StubService()
        
        // When
        try await watch("r1", to: sink).value
        
        // Then
        #expect(sink.frames.count == 1)
        #expect(sink.frames.first?["result"]?["runs"]?.arrayValue?.map { run in run["status"] } == ["ok"])
    }
    
    @Test("A run the daemon does not know is answered with no rows, also where one below it is known")
    func unknownTargetHasNoRows() async throws {
        // Given
        try await pool.register("below", under: "forgotten")
        let sink = StubService()
        
        // When
        try await watch("forgotten", to: sink).value
        try await watch("never", to: sink).value
        
        // Then
        #expect(sink.frames.map { frame in frame["result"] } == [["runs": []], ["runs": []]])
    }
    
    @Test("A reader that takes nothing for a while is told the last state of the run alone")
    func slowReaderIsToldTheLastState() async throws {
        // Given
        let sink = StalledReader()
        let sut = watch(to: sink)
        try await watched()
        
        // When
        try await pool.register("r1")
        await pool.markStarted(runID: "r1")
        await pool.cancel(runID: "r1")
        await pool.unregister(runID: "r1")
        await sink.resume()
        
        // Then
        while await sink.frames.count < 2 { try await Task.sleep(for: .milliseconds(5)) }
        try await Task.sleep(for: .milliseconds(100))
        #expect(await sink.frames.dropFirst().map { line in line["run"]?["state"] } == ["ended"])
        #expect(await !sink.isClosed)
        
        sut.cancel()
        try await sut.value
        #expect(await !sink.isClosed, "a watch its reader left closes nothing")
    }
    
    @Test("A reader that missed an end the daemon has forgotten has its connection closed")
    func forgottenEndClosesTheConnection() async throws {
        // Given
        let sink = StalledReader()
        let sut = watch(to: sink)
        try await watched()
        
        // When
        for index in 0...1_024 {
            try await pool.register("r\(index)")
            await pool.unregister(runID: "r\(index)")
        }
        
        await sink.resume()
        try await sut.value
        
        // Then
        #expect(await sink.isClosed)
        #expect(await sink.frames.count == 1)
    }
    
    @Test("The daemon closes the connection of a watcher it dropped after the lines it wrote")
    func droppedWatcherReadsTheConnectionEnd() async throws {
        // Given
        let authority = TokenAuthority()
        let method = WorkflowWatchMethod(pool: pool)
        let sut = ServedConnection(router: RPCRouter(
            methods: [
                RPCMethod("workflow.watch", .streaming(.token) { request, claims, sink in
                    try await method.handle(request, claims: claims, sink: sink)
                })
            ],
            authority: authority
        ))
        let token = authority.mint(Self.operatorClaims)
        sut.send(#"{"id":"w-1","method":"workflow.watch","params":{"token":"\#(token)"}}"#)
        _ = try await sut.read()
        
        // When
        for index in 0..<4_000 {
            try await pool.register("r\(index)")
            await pool.unregister(runID: "r\(index)")
        }
        
        // Then
        var lines = 0
        
        while case .line = try await sut.read(within: .seconds(10)) { lines += 1 }
        
        #expect(try await sut.read(within: .milliseconds(100)) == .ended)
        #expect(lines < 4_000)
    }
    
    @Test("A run's token sees its own run and the runs below it, whatever its principal", arguments: ["cli:t", "system:admin"])
    func runTokenSeesItsOwnTree(principal: String) async throws {
        // Given
        try await pool.register("top")
        try await pool.register("own", under: "top")
        try await pool.register("child", under: "own")
        try await pool.register("sibling", under: "top")
        let claims = TokenClaims(principal: principal, runID: "own")
        let sink = StubService()
        
        // When
        let every = watch(to: sink, claims: claims)
        _ = try await sink.frame(0)
        await pool.unregister(runID: "sibling")
        await pool.unregister(runID: "child")
        _ = try await sink.frame(1)
        every.cancel()
        try await every.value
        let below = StubService()
        try await watch("child", to: below, claims: claims).value
        
        // Then
        #expect(sink.frames.first?["result"]?["runs"]?.arrayValue?.map { run in run["run_id"] } == ["own", "child"])
        #expect(sink.frames.dropFirst().map { line in line["run"]?["run_id"] } == ["child"])
        #expect(below.frames.first?["result"]?["runs"]?.arrayValue?.map { run in run["run_id"] } == ["child"])
    }
    
    @Test("A run's token that names another run is refused where the daemon knows the run, and told nothing where not")
    func runTokenIsRefusedAnotherRun() async throws {
        // Given
        try await pool.register("top")
        try await pool.register("own", under: "top")
        try await pool.register("sibling", under: "top")
        await pool.unregister(runID: "sibling")
        let claims = TokenClaims(principal: "system:admin", runID: "own")
        
        for runID in ["top", "sibling"] {
            let sink = StubService()
            
            // When / Then
            await #expect(throws: ProtocolError.self) { try await watch(runID, to: sink, claims: claims).value }
            #expect(sink.frames.isEmpty)
        }
        
        let sink = StubService()
        try await watch("never", to: sink, claims: claims).value
        #expect(sink.frames.map { frame in frame["result"] } == [["runs": []]])
    }
    
    @Test("A run id that is no text is refused", arguments: [JSONValue.int(1), .string(""), .null])
    func malformedRunIDIsRefused(runID: JSONValue) async throws {
        // Given
        let sut = WorkflowWatchMethod(pool: pool)
        let request = RPCRequest(id: "w-1", method: "workflow.watch", params: ["run_id": runID])
        
        // When / Then
        await #expect(throws: ProtocolError.self) {
            try await sut.handle(request, claims: Self.operatorClaims, sink: StubService())
        }
    }
    
    @Test("A run and the child it dispatches are told of in their tree, the child's end before the parent's")
    func dispatchedChildEndsFirst() async throws {
        // Given
        let fixture = SchedulerFixture("workflow-watch")
        let directory = try fixture.temporary.make("wf")
        try fixture.write(
            .init(path: "child.yaml", yaml: "returns: String\nresult: secret"),
            to: directory
        )
        try fixture.write(
            .init(
                path: "parent.yaml",
                yaml: "returns: Any\nfailing: anything\nresult: { call: { procedure: dispatch, arguments: { path: child.yaml } } }"
            ),
            to: directory
        )
        let reader = try fixture.reader(directory: directory)
        let runner = fixture.runner(workflows: reader, pool: pool)
        let sink = StubService()
        let sut = watch(to: sink)
        _ = try await sink.frame(0)
        
        // When
        let result = try await runner.dispatch(
            try await reader.workflow(at: "parent.yaml"),
            inputs: [:],
            principal: "system:runner",
            origin: .rpc,
            runID: "wf-parent",
            mode: .awaited
        )
        
        while !sink.frames.contains(where: { line in
            line["run"]?["run_id"] == "wf-parent" && line["run"]?["state"] == "ended"
        }) { try await Task.sleep(for: .milliseconds(5)) }
        
        sut.cancel()
        
        // Then
        let ended = sink.frames.compactMap { line in line["run"] }.filter { run in run["state"] == "ended" }
        #expect(result.failure == nil)
        #expect(ended.map { run in run["workflow_name"] } == ["child.yaml", "parent.yaml"])
        #expect(ended.first?["parent_run_id"] == "wf-parent")
        #expect(ended.first?["root_id"] == "wf-parent")
        #expect(ended.first?["async"] == false)
        #expect(ended.last?["duration_ms"] == .int(result.durationMs))
        #expect(!String(describing: sink.frames).contains("secret"), "the value a run returned is not told")
    }
    
    @Test("A run cancelled as soon as it is accepted ends as cancelled, with its start and its duration")
    func runCancelledAtOnceEndsWithItsStart() async throws {
        // Given
        let fixture = SchedulerFixture("workflow-watch-async")
        let reader = try fixture.reader(directory: nil)
        let dispatch = WorkflowDispatchMethod(
            runner: fixture.runner(workflows: reader, pool: pool),
            workflows: reader,
            workRegistry: WorkRegistry()
        )
        
        for _ in 0..<20 {
            let accepted = try await dispatch.handle(
                RPCRequest(
                    id: "d-1",
                    method: "workflow.dispatch",
                    params: [
                        "spec": [
                            "failing": "anything",
                            "body": [["value": ["call": ["procedure": "shell", "arguments": ["command": ["/bin/sleep", "5"]]]]]]
                        ],
                        "async": true
                    ]
                ),
                claims: Self.operatorClaims
            )
            let runID = try #require(accepted["run_id"]?.stringValue)
            let sink = StubService()
            let sut = watch(runID, to: sink)
            
            // When
            await pool.cancel(runID: runID)
            try await sut.value
            
            // Then
            let line = try #require(sink.frames.last)
            let run = try #require(line["run"] ?? line["result"]?["runs"]?.arrayValue?.first)
            #expect(run["async"] == true)
            #expect(run["state"] == "ended")
            #expect(run["error"]?["type"] == "RunCancelled")
            #expect(run["started_at"] != nil)
            #expect(run["duration_ms"] != nil)
        }
    }
    
    // MARK: - Public
    // MARK: - Private
    private func watch(
        _ runID: String? = nil,
        to sink: any EventSink,
        claims: TokenClaims = operatorClaims
    ) -> Task<Void, any Error> {
        let sut = WorkflowWatchMethod(pool: pool)
        let request = RPCRequest(
            id: "w-1",
            method: "workflow.watch",
            params: runID.map { runID in ["run_id": .string(runID)] } ?? [:]
        )
        
        return Task { try await sut.handle(request, claims: claims, sink: sink) }
    }
    
    /// Returns once a watch has begun, which a sink that takes nothing does not tell.
    private func watched() async throws {
        while await pool.watcherCount == 0 { try await Task.sleep(for: .milliseconds(5)) }
    }
}
