//
//  CodexToolHookTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/24/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("CodexToolHook Tests")
struct CodexToolHookTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("a command's start tells the observer of the call, and no decision is an empty answer")
    func startTellsOfTheCall() async throws {
        // Given
        let thread = try CodexHookFixture()
        defer { thread.remove() }
        let observer = StubToolCallObserver()
        let sut = CodexToolHook(toolCalls: observer, terminator: SubprocessTerminator())
        
        // When
        let reply = await sut.answer(thread.start("c1"))
        
        // Then
        #expect(reply == BackendHookReply())
        #expect(
            observer.started == [
                ToolUse(id: "c1", name: "Bash", input: ["command": "echo hi"], command: "echo hi")
            ]
        )
    }
    
    @Test("each call the hooks tell of is told once at its start and once at its end, a left one as the process ends")
    func hookedCallsAreToldAsTheyGo() async throws {
        // Given
        let thread = try CodexHookFixture()
        defer { thread.remove() }
        let events = OrderedCollector<AgentTurnEvent>()
        let sut = CodexToolHook(
            toolCalls: StubToolCallObserver(denying: ["c1": "not here"]),
            terminator: SubprocessTerminator(),
            onEvent: { event in events.append(event) }
        )
        let use = { id in ToolUse(id: id, name: "Bash", input: ["command": "echo hi"], command: "echo hi") }
        
        // When
        _ = await sut.answer(thread.start("c1"))
        _ = await sut.answer(thread.start("c2"))
        _ = await sut.answer(thread.start("c3"))
        try thread.writeCommand("c3")
        _ = await sut.answer(thread.end("c3"))
        let beforeTheEnd = events.elements
        try thread.writeCommand("c2", status: "failed", exitCode: 1, output: "no")
        _ = await sut.finish([])
        
        // Then
        #expect(
            beforeTheEnd == [
                .toolStarted(use("c1")),
                .toolEnded(use("c1"), ToolOutcome(status: .denied, output: "not here")),
                .toolStarted(use("c2")),
                .toolStarted(use("c3")),
                .toolEnded(use("c3"), ToolOutcome(output: "hi\n"))
            ]
        )
        #expect(
            Array(events.elements.dropFirst(5)) == [.toolEnded(use("c2"), ToolOutcome(status: .failed, output: "no"))]
        )
    }
    
    @Test("a call is a subagent's where the hook names one, at its start and in the turn's calls")
    func subagentsCallIsToldApart() async throws {
        // Given
        let thread = try CodexHookFixture()
        defer { thread.remove() }
        let observer = StubToolCallObserver()
        let sut = CodexToolHook(toolCalls: observer, terminator: SubprocessTerminator())
        
        // When
        _ = await sut.answer(thread.start("c1"))
        _ = await sut.answer(thread.start("c2", isSubagents: true))
        let calls = await sut.finish([])
        
        // Then
        #expect(observer.started.map(\.isSubagents) == [false, true])
        #expect(calls.map(\.isSubagents) == [false, true])
    }
    
    @Test("a patch is a call without a command line, though its input names its text one")
    func patchHasNoCommandLine() async throws {
        // Given
        let thread = try CodexHookFixture()
        defer { thread.remove() }
        let observer = StubToolCallObserver()
        let sut = CodexToolHook(toolCalls: observer, terminator: SubprocessTerminator())
        
        // When
        _ = await sut.answer(thread.start("c1", tool: "apply_patch", input: ["command": .string(CodexHookFixture.patch)]))
        
        // Then
        #expect(observer.started.map(\.command) == [nil])
    }
    
    @Test("a denial is written as codex's permission decision with its reason, and ends nothing else")
    func denialIsWrittenWithItsReason() async throws {
        // Given
        let thread = try CodexHookFixture()
        defer { thread.remove() }
        let observer = StubToolCallObserver(decision: .deny(reason: "not here"))
        let sut = CodexToolHook(toolCalls: observer, terminator: SubprocessTerminator())
        
        // When
        let reply = await sut.answer(thread.start("c1"))
        
        // Then
        #expect(
            reply == BackendHookReply(
                output: #"{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"not here"}}"#
            )
        )
        #expect(await sut.failure == nil)
    }
    
    @Test("what a call's end adds is the hook's context, and a denied call's goes with the denial")
    func contextGoesWithTheAnswerThatEndsTheCall() async throws {
        // Given
        let thread = try CodexHookFixture()
        defer { thread.remove() }
        let observer = StubToolCallObserver(denying: ["c1": "not here"], adding: ["c1": "one", "c2": "two"])
        let sut = CodexToolHook(toolCalls: observer, terminator: SubprocessTerminator())
        
        // When
        let denied = await sut.answer(thread.start("c1"))
        let started = await sut.answer(thread.start("c2"))
        let ended = await sut.answer(thread.end("c2"))
        
        // Then
        #expect(
            denied == BackendHookReply(
                output: #"{"hookSpecificOutput":{"additionalContext":"one","hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"not here"}}"#
            )
        )
        #expect(started == BackendHookReply())
        #expect(
            ended == BackendHookReply(
                output: #"{"hookSpecificOutput":{"additionalContext":"two","hookEventName":"PostToolUse"}}"#
            )
        )
        #expect(observer.contextLimits == [nil, nil])
    }
    
    @Test("a text returned once codex is over is unread, though calls it left open still end")
    func textReturnedOnceCodexIsOverIsUnread() async throws {
        // Given
        let thread = try CodexHookFixture()
        defer { thread.remove() }
        let unread = OrderedCollector<String>()
        let replies = OrderedCollector<BackendHookReply>()
        let (waits, waiting) = AsyncStream<Void>.makeStream()
        let (ends, ending) = AsyncStream<Void>.makeStream()
        let (answers, answered) = AsyncStream<Void>.makeStream()
        let loop = ToolEventLoop(
            lifecycle: AgentSessionLifecycle(onToolEnd: { use, _, add in
                guard use.id == "k1" else {
                    // Left open, so it ends as codex is over, and holds the turn until `k1` is answered.
                    ending.finish()
                    
                    for await _ in answers {}
                    
                    return
                }
                
                waiting.finish()
                
                for await _ in ends {}
                
                await add(AddedContext(invoke: UUID(), text: "late"))
            }),
            slots: FreeStepSlot(),
            onUnread: { contexts in
                for context in contexts { unread.append(context.text) }
            }
        )
        
        // When
        _ = try await loop.run(
            telling: { _ in },
            { toolCalls, _ in
                let sut = CodexToolHook(toolCalls: try #require(toolCalls), terminator: SubprocessTerminator())
                _ = await sut.answer(thread.start("k1", isSubagents: true))
                _ = await sut.answer(thread.start("c1"))
                
                Task {
                    replies.append(await sut.answer(thread.end("k1", isSubagents: true)))
                    answered.finish()
                }
                
                for await _ in waits {}
                
                return AgentInvocationResult(text: "", toolEvents: await sut.finish([]), durationMs: 0)
            }
        )
        
        // Then
        #expect(replies.elements == [BackendHookReply()])
        #expect(unread.elements == ["late"])
    }
    
    @Test("an allow, which codex has no answer for, denies the tool, ends the call and fails the turn")
    func allowFailsTheTurn() async throws {
        // Given
        let thread = try CodexHookFixture()
        defer { thread.remove() }
        let observer = StubToolCallObserver(decision: .allow)
        let sut = CodexToolHook(toolCalls: observer, terminator: SubprocessTerminator())
        
        // When
        let reply = await sut.answer(thread.start("c1"))
        let later = await sut.answer(thread.start("c2"))
        
        // Then
        let failure = try #require(await sut.failure as? BackendHookUnsupported)
        
        #expect(failure.message.contains("tool_start allowed a call of Bash"), "\(failure.message)")
        #expect(reply.output.contains(#""permissionDecision":"deny""#), "\(reply.output)")
        #expect(later.output.contains(#""permissionDecision":"deny""#), "\(later.output)")
        #expect(observer.started.map(\.id) == ["c1"], "a turn that failed starts no more tools")
        #expect(observer.ended.map(\.outcome) == [ToolOutcome(status: .failed, output: failure.message)])
    }
    
    @Test("a handler that fails denies the tool and ends the process", arguments: ["PreToolUse", "PostToolUse"])
    func handlerFailureEndsTheProcess(event: String) async throws {
        // Given
        let thread = try CodexHookFixture()
        defer { thread.remove() }
        let terminator = SubprocessTerminator()
        let observer = StubToolCallObserver(
            failure: BackendProtocolViolation("no"),
            failsAtStart: event == "PreToolUse"
        )
        let sut = CodexToolHook(toolCalls: observer, terminator: terminator)
        
        // When
        let start = await sut.answer(thread.start("c1"))
        let end = await sut.answer(thread.end("c1"))
        let process = try await Subprocess.run(
            executable: "/bin/sleep",
            arguments: ["60"],
            cwd: nil,
            environment: nil,
            terminator: terminator
        )
        
        // Then
        #expect(start.output.contains(#""permissionDecisionReason":"no""#) == (event == "PreToolUse"), "\(start.output)")
        #expect(end == BackendHookReply())
        #expect((await sut.failure as? BackendProtocolViolation)?.message == "no")
        #expect(process.exitCode == 128 + SIGTERM)
    }
    
    @Test("an end tells what the tool returned, and how it ended as the thread's rollout has it", arguments: [
        ("completed", 0, ToolStatus.succeeded),
        ("failed", 3, ToolStatus.failed)
    ])
    func endReadsItsStatusFromTheRollout(status: String, exitCode: Int, expected: ToolStatus) async throws {
        // Given
        let thread = try CodexHookFixture()
        defer { thread.remove() }
        let observer = StubToolCallObserver()
        let sut = CodexToolHook(toolCalls: observer, terminator: SubprocessTerminator())
        _ = await sut.answer(thread.start("c1"))
        
        // When
        try thread.writeCommand("c1", status: status, exitCode: exitCode)
        let reply = await sut.answer(thread.end("c1", response: "bad\n"))
        
        // Then
        #expect(reply == BackendHookReply())
        #expect(observer.ended.map(\.outcome) == [ToolOutcome(status: expected, output: "bad\n")])
    }
    
    @Test("a subagent's call ends as the rollout of its own thread has it")
    func subagentsCallIsReadFromItsOwnThread() async throws {
        // Given
        let (parent, child) = (try CodexHookFixture("parent"), try CodexHookFixture("child"))
        defer {
            parent.remove()
            child.remove()
        }
        let observer = StubToolCallObserver()
        let sut = CodexToolHook(toolCalls: observer, terminator: SubprocessTerminator())
        _ = await sut.answer(parent.start("w1", tool: "multi_agent_v1wait_agent", input: [:]))
        _ = await sut.answer(child.start("k1", isSubagents: true))
        
        // When
        try parent.writeCommand("k1")
        try child.writeCommand("k1", status: "failed", exitCode: 1)
        _ = await sut.answer(child.end("k1", isSubagents: true))
        
        // Then
        #expect(observer.ended.map(\.use.id) == ["k1"])
        #expect(observer.ended.map(\.outcome.status) == [.failed])
    }
    
    @Test("a tool whose item has no status, as an image looked at, did what it was called for")
    func itemWithoutAStatusSucceeded() async throws {
        // Given
        let thread = try CodexHookFixture()
        defer { thread.remove() }
        let observer = StubToolCallObserver()
        let sut = CodexToolHook(toolCalls: observer, terminator: SubprocessTerminator())
        _ = await sut.answer(thread.start("c1", tool: "view_image", input: ["path": "a.png"]))
        
        // When
        try thread.write(["type": "ImageView", "id": "c1", "path": "file:///work/a.png"])
        _ = await sut.answer(
            thread.end("c1", tool: "view_image", input: ["path": "a.png"], response: [["type": "input_image"]])
        )
        
        // Then
        #expect(observer.ended.map(\.outcome) == [ToolOutcome(output: #"[{"type":"input_image"}]"#)])
    }
    
    @Test("a call no hook ended ends with the process, as the rollout has its item", arguments: [
        (
            ["type": "McpToolCall", "status": "failed", "result": ["content": [["type": "text", "text": "it went wrong"]], "isError": true]],
            ToolOutcome(status: .failed, output: #"{"content":[{"text":"it went wrong","type":"text"}],"isError":true}"#)
        ),
        (
            ["type": "McpToolCall", "status": "failed", "error": ["message": "tool call failed for `bad/broken`"]],
            ToolOutcome(status: .failed, output: "tool call failed for `bad/broken`")
        ),
        (
            ["type": "FileChange", "status": "failed", "stdout": "", "stderr": "Failed to write file /System/made.txt\n"],
            ToolOutcome(status: .failed, output: "Failed to write file /System/made.txt\n")
        ),
        (
            ["type": "CommandExecution", "status": "completed", "exit_code": 0, "aggregated_output": "late\n"],
            ToolOutcome(output: "late\n")
        )
    ] as [([String: JSONValue], ToolOutcome)])
    func callWithoutAnEndHookEndsAsRecorded(item: [String: JSONValue], expected: ToolOutcome) async throws {
        // Given
        let id = CodexHookFixture.nestedID
        let thread = try CodexHookFixture()
        defer { thread.remove() }
        let observer = StubToolCallObserver()
        let sut = CodexToolHook(toolCalls: observer, terminator: SubprocessTerminator())
        _ = await sut.answer(thread.start(id))
        
        // When
        try thread.write(.object(item.merging(["id": .string(id)]) { own, _ in own }))
        let endedBefore = observer.ended.count
        let events = await sut.finish([])
        
        // Then
        #expect(endedBefore == 0)
        #expect(observer.ended.map(\.use.id) == [id])
        #expect(observer.ended.map(\.outcome) == [expected])
        #expect(events.map { event in ToolOutcome(event) } == [expected])
    }
    
    @Test("a call the rollout has no end of ends failed with the process, with what the agent read of it", arguments: [
        (#"exec_command failed: CreateProcess { message: "Rejected(\"`/bin/zsh -lc 'touch x'` rejected: not touched\")" }"#),
        ("Process running with session ID 61666\n"),
        (nil)
    ] as [String?])
    func callWithoutARecordedEndFails(answer: String?) async throws {
        // Given
        let thread = try CodexHookFixture()
        defer { thread.remove() }
        let observer = StubToolCallObserver()
        let sut = CodexToolHook(toolCalls: observer, terminator: SubprocessTerminator())
        _ = await sut.answer(thread.start("c1"))
        
        // When
        if let answer { try thread.writeAnswer("c1", .string(answer)) }
        
        _ = await sut.finish([])
        
        // Then
        #expect(
            observer.ended.map(\.outcome) == [
                ToolOutcome(status: .failed, output: answer ?? "codex has no record of the call's end")
            ]
        )
    }
    
    @Test("a patch by the shell ends at its own hook, and its command as the rollout has it")
    func patchByTheShellEndsBothCalls() async throws {
        // Given
        let output = "Success. Updated the following files:\nA made.txt\n"
        let command: JSONValue = ["command": .string("apply_patch <<'EOF'\n\(CodexHookFixture.patch)\nEOF")]
        let patch: JSONValue = ["command": .string(CodexHookFixture.patch)]
        let patchID = "01a2a829-7b45-7861-ad8b-02f36389404b"
        let thread = try CodexHookFixture()
        defer { thread.remove() }
        let observer = StubToolCallObserver()
        let sut = CodexToolHook(toolCalls: observer, terminator: SubprocessTerminator())
        _ = await sut.answer(thread.start("c1", input: command))
        _ = await sut.answer(thread.start(patchID, tool: "apply_patch", input: patch))
        
        // When
        try thread.write(["type": "FileChange", "id": "c1", "status": "completed", "stdout": .string(output), "stderr": ""])
        _ = await sut.answer(thread.end(patchID, tool: "apply_patch", input: patch, response: .string(output)))
        _ = await sut.finish([])
        
        // Then
        #expect(observer.ended.map(\.use.id) == [patchID, "c1"])
        #expect(observer.ended.map(\.outcome) == Array(repeating: ToolOutcome(output: output), count: 2))
    }
    
    @Test("a handler that fails at an end the process left fails the turn")
    func handlerFailureAtTheLastEndFailsTheTurn() async throws {
        // Given
        let thread = try CodexHookFixture()
        defer { thread.remove() }
        let observer = StubToolCallObserver(failure: BackendProtocolViolation("no"), failsAtStart: false)
        let sut = CodexToolHook(toolCalls: observer, terminator: SubprocessTerminator())
        _ = await sut.answer(thread.start("c1"))
        
        // When
        _ = await sut.finish([])
        
        // Then
        #expect((await sut.failure as? BackendProtocolViolation)?.message == "no")
    }
    
    @Test("the turn's calls are each once: the hooks' as they told of them, and the stream's that have no hook")
    func turnsCallsAreTheHooksAndTheHookless() async throws {
        // Given
        let thread = try CodexHookFixture()
        defer { thread.remove() }
        let observer = StubToolCallObserver(denying: [CodexHookFixture.nestedID: "not here"])
        let sut = CodexToolHook(toolCalls: observer, terminator: SubprocessTerminator())
        let stream = CodexEventStream.parse(
            #"""
            {"type":"item.completed","item":{"id":"item_0","type":"tool_call","tool":"exec_command"}}
            {"type":"item.completed","item":{"id":"item_1","type":"command_execution","command":"/bin/zsh -lc 'echo hi'","aggregated_output":"hi\n","exit_code":0,"status":"completed"}}
            {"type":"item.completed","item":{"id":"item_2","type":"collab_tool_call","tool":"wait","prompt":null,"status":"completed"}}
            {"type":"item.completed","item":{"id":"item_3","type":"web_search","query":"swift"}}
            {"type":"item.completed","item":{"id":"item_4","type":"tool_call","tool":"exec"}}
            {"type":"item.completed","item":{"id":"item_5","type":"tool_call","tool":"wait"}}
            {"type":"item.completed","item":{"id":"item_6","type":"tool_call","tool":"write_stdin"}}
            {"type":"item.completed","item":{"id":"item_7","type":"tool_call","tool":"tool_search"}}
            """#
        )
        _ = await sut.answer(thread.start(CodexHookFixture.nestedID, input: ["command": "echo no"]))
        _ = await sut.answer(thread.start("c1"))
        try thread.writeCommand("c1")
        _ = await sut.answer(thread.end("c1"))
        
        // When
        let events = await sut.finish(stream.toolEvents)
        
        // Then
        #expect(events.map(\.id) == [CodexHookFixture.nestedID, "c1", "item_3", "item_4", "item_5", "item_6", "item_7"])
        #expect(events.prefix(2).map(\.name) == ["Bash", "Bash"])
        #expect(events.prefix(2).map(\.command) == ["echo no", "echo hi"])
        #expect(events.prefix(2).map(\.input) == [#"{"command":"echo no"}"#, #"{"command":"echo hi"}"#])
        #expect(events.prefix(2).map(\.result) == ["not here", "hi\n"])
        #expect(events.prefix(2).map(\.isError) == [true, false])
    }
    
    @Test("an input that names no tool call blocks, as does an event Forge set no hook at")
    func malformedInputBlocks() async throws {
        // Given
        let sut = CodexToolHook(toolCalls: StubToolCallObserver(), terminator: SubprocessTerminator())
        
        // When
        let nameless = await sut.answer(["hook_event_name": "PreToolUse"])
        let unknown = await sut.answer(["hook_event_name": "Stop", "tool_use_id": "c1", "tool_name": "Bash"])
        
        // Then
        #expect(nameless.exitCode == 2)
        #expect(unknown.exitCode == 2)
    }
    
    // MARK: - Public
    // MARK: - Private
}
