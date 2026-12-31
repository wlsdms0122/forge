//
//  AntigravityToolHookTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/31/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("AntigravityToolHook Tests")
struct AntigravityToolHookTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("a call is told of at its start and its end, by its step, with its command")
    func callIsToldOf() async throws {
        // Given
        let observer = StubToolCallObserver()
        let events = OrderedCollector<AgentTurnEvent>()
        let sut = AntigravityToolHook(
            toolCalls: observer,
            terminator: SubprocessTerminator(),
            onEvent: { event in events.append(event) }
        )
        
        // When
        let start = await sut.answer(payload("PreToolUse", step: 2))
        let end = await sut.answer(payload("PostToolUse", step: 2, result: "Command exited with code 3.\n\nx"))
        
        // Then
        #expect([start, end] == [BackendHookReply(output: "{}"), BackendHookReply(output: "{}")])
        #expect(observer.started.map(\.id) == ["2"])
        #expect(observer.started.map(\.command) == ["echo hi"])
        #expect(observer.started.map(\.isSubagents) == [false])
        #expect(observer.ended.map(\.outcome) == [ToolOutcome(status: .failed, output: "Command exited with code 3.\n\nx")])
        #expect(events.elements.count == 2)
    }
    
    @Test("a decision is answered in agy's words, and a denied call ends there", arguments: [
        (.allow, ["decision": "auto_approve"], ToolOutcome.unended),
        (.deny(reason: "not now"), ["decision": "deny", "reason": "not now"], "not now")
    ] as [(ToolDecision, JSONValue, String)])
    func decisionIsAnswered(decision: ToolDecision, answer: JSONValue, result: String) async throws {
        // Given
        let sut = AntigravityToolHook(
            toolCalls: StubToolCallObserver(decision: decision),
            terminator: SubprocessTerminator()
        )
        
        // When
        let reply = await sut.answer(payload("PreToolUse", step: 2))
        
        // Then
        #expect(try JSONDecoder().decode(JSONValue.self, from: Data(reply.output.utf8)) == answer)
        #expect(await sut.finish([]).map(\.result) == [result])
    }
    
    @Test("what was returned at a call is read with the next request of the agent that made it, once")
    func textGoesWithTheNextRequest() async throws {
        // Given
        let observer = StubToolCallObserver(adding: ["2": "one", "3": "two", "sub/2": "theirs"])
        let sut = AntigravityToolHook(toolCalls: observer, terminator: SubprocessTerminator())
        
        for (conversation, step) in [("main", 2), ("main", 3), ("sub", 2)] {
            _ = await sut.answer(payload("PreToolUse", of: conversation, step: step))
            _ = await sut.answer(payload("PostToolUse", of: conversation, step: step))
        }
        
        // When
        let replies = [
            await sut.answer(payload("PreInvocation", of: "sub")),
            await sut.answer(payload("PreInvocation")),
            await sut.answer(payload("PreInvocation"))
        ]
        
        // Then
        let texts = try replies.map { reply in
            try JSONDecoder().decode(JSONValue.self, from: Data(reply.output.utf8))["injectSteps"]?
                .arrayValue?.first?["systemMessage"]?["systemMessage"]?.stringValue
        }
        #expect(texts == ["theirs", "one\n\ntwo", nil])
        #expect(observer.started.map(\.isSubagents) == [false, false, true])
    }
    
    @Test("the texts of calls made at once go in the order they were returned")
    func textsGoInTheOrderReturned() async throws {
        // Given
        let observer = StubToolCallObserver(adding: ["sub/2": "first made", "sub/3": "first over"])
        let sut = AntigravityToolHook(toolCalls: observer, terminator: SubprocessTerminator())
        
        for (event, step) in [("PreToolUse", 2), ("PreToolUse", 3), ("PostToolUse", 3), ("PostToolUse", 2)] {
            _ = await sut.answer(payload(event, of: "sub", step: step))
        }
        
        // When
        let reply = await sut.answer(payload("PreInvocation", of: "sub"))
        
        // Then
        #expect(reply.output.contains(#"first over\n\nfirst made"#))
    }
    
    @Test("a handler that fails keeps its tool from running, and starts no other and no request")
    func failureEndsTheTurn() async throws {
        // Given
        let observer = StubToolCallObserver(failure: BackendProtocolViolation("no"))
        let sut = AntigravityToolHook(toolCalls: observer, terminator: SubprocessTerminator())
        
        // When
        let replies = [
            await sut.answer(payload("PreToolUse", step: 2)),
            await sut.answer(payload("PreToolUse", step: 3)),
            await sut.answer(payload("PreInvocation"))
        ]
        
        // Then
        #expect(replies.prefix(2).allSatisfy { reply in reply.output.contains(#""decision":"deny""#) })
        #expect(replies[2].output.contains(#""terminationBehavior":"terminate""#))
        #expect(observer.started.count == 1)
        #expect(await sut.failure is BackendProtocolViolation)
    }
    
    @Test("a call agy refused has no end hook, and ends as its stream has it")
    func refusedCallEndsAsTheStreamHasIt() async throws {
        // Given
        let observer = StubToolCallObserver()
        let sut = AntigravityToolHook(toolCalls: observer, terminator: SubprocessTerminator())
        _ = await sut.answer(payload("PreToolUse", step: 2))
        
        // When
        let events = await sut.finish([
            ToolEvent(id: "2", name: "run_command", result: "refused", isError: true, completedAt: Date()),
            ToolEvent(id: "4", name: "finish")
        ])
        
        // Then
        #expect(events.map(\.id) == ["2", "4"])
        #expect(observer.ended.map(\.outcome) == [ToolOutcome(status: .failed, output: "refused")])
        #expect(observer.isProcessOver)
    }
    
    @Test("the line of a hook that failed answers for it, and that of one that did not answers what it said", arguments: [
        ("PreToolUse", #"{"decision":"deny","reason":"forge: the hook did not answer"}"#),
        ("PostToolUse", "{}"),
        (
            "PreInvocation",
            #"{"injectSteps":[{"errorMessage":{"userMessage":"forge: the hook did not answer"}}],"terminationBehavior":"terminate"}"#
        )
    ])
    func lineAnswersForAFailedHook(event: String, answer: String) async throws {
        // Given
        let failing = AntigravityToolHook.line(running: "echo no; exit 2", at: event)
        let speaking = AntigravityToolHook.line(running: "printf '{\"it''s\":1}'", at: event)
        
        // When
        let results = [
            try await Subprocess.run(executable: "/bin/sh", arguments: ["-c", failing], cwd: nil, environment: nil),
            try await Subprocess.run(executable: "/bin/sh", arguments: ["-c", speaking], cwd: nil, environment: nil)
        ]
        
        // Then
        let answers = try results.map { result in
            try JSONDecoder().decode(JSONValue.self, from: Data(result.stdout.utf8))
        }
        #expect(answers == [try JSONDecoder().decode(JSONValue.self, from: Data(answer.utf8)), ["its": 1]])
    }
    
    @Test("an input that names no call is blocked", arguments: [
        ["hookEventName": "PreToolUse"],
        ["hookEventName": "PreToolUse", "conversationId": "main"],
        ["hookEventName": "Stop", "conversationId": "main", "stepIdx": 1, "toolCall": ["name": "x"]]
    ] as [JSONValue])
    func unknownInputIsBlocked(payload: JSONValue) async throws {
        // Given
        let sut = AntigravityToolHook(toolCalls: StubToolCallObserver(), terminator: SubprocessTerminator())
        
        // When
        let reply = await sut.answer(payload)
        
        // Then
        #expect(reply.exitCode == 2)
    }
    
    // MARK: - Public
    // MARK: - Private
    /// What agy 1.6.6 hands a hook of the conversation `main` or of a subagent's.
    private func payload(
        _ event: String,
        of conversation: String = "main",
        step: Int? = nil,
        result: String = "Command exited with code 0.\n\nhi"
    ) -> JSONValue {
        var payload: [String: JSONValue] = [
            "hookEventName": .string(event),
            "conversationId": .string(conversation),
            "rootConversationId": "main"
        ]
        
        if let step {
            payload["stepIdx"] = .int(step)
            payload["toolCall"] = ["id": "call_1", "name": "run_command", "args": ["CommandLine": "echo hi"]]
        }
        
        if event == "PostToolUse" {
            payload["result"] = .string(result)
            payload["error"] = ""
        }
        
        return .object(payload)
    }
}
