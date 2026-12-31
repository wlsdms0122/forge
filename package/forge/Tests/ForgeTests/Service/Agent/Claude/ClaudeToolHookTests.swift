//
//  ClaudeToolHookTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/1/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("ClaudeToolHook Tests")
struct ClaudeToolHookTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Lifecycle
    // MARK: - Test
    @Test("the settings run the command at a tool's start, end and failure, with no tool left out")
    func settingsRunTheCommandAtEveryToolEvent() throws {
        // Given
        
        // When
        let settings = try Self.json(ClaudeToolHook.settings(command: "'/bin/forge' hook"))
        
        // Then
        for event in ["PreToolUse", "PostToolUse", "PostToolUseFailure"] {
            let entry = settings["hooks"]?[event]?.arrayValue?.first
            
            #expect(entry?["matcher"]?.stringValue == "*", "\(event)")
            #expect(entry?["hooks"]?.arrayValue?.first?["command"]?.stringValue == "'/bin/forge' hook", "\(event)")
            #expect(entry?["hooks"]?.arrayValue?.first?["type"]?.stringValue == "command", "\(event)")
        }
    }
    
    @Test("ClaudeBackend passes FORGE_HOOK only when observed and keeps hook settings free of the name")
    func claudeBackendPassesHookNameInEnvironment() async throws {
        // Given
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("fake-claude-hook-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        
        let executable = directory.appendingPathComponent("fakeclaude")
        let script = #"""
            #!/bin/sh
            home=$(dirname "$0")
            call=$(($(cat "$home/calls" 2>/dev/null || echo 0) + 1))
            echo "$call" > "$home/calls"
            printf '%s\n' "$@" > "$home/args.$call"
            if [ "${FORGE_HOOK+x}" = x ]; then printf '%s' "$FORGE_HOOK" > "$home/hook.$call"; fi
            echo '{"type":"result","result":"ok","session_id":"s1","usage":{"input_tokens":1,"output_tokens":1}}'
            """#
        try script.write(to: executable, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
        
        let relay = BackendHookRelay(executable: "/bin/forge")
        let sut = ClaudeBackend(executable: executable.path, hooks: relay)
        let observed = try Agent(model: "claude", environment: [BackendHookRelay.environmentVariable: "leaked"])
        let unobserved = try Agent(model: "claude", environment: [BackendHookRelay.environmentVariable: "leaked"])
        
        // When
        _ = try await sut.invoke(AgentInvocation(id: "1", agent: observed, prompt: "hi", toolCalls: StubToolCallObserver()))
        _ = try await sut.invoke(AgentInvocation(id: "2", agent: unobserved, prompt: "hi", toolCalls: nil))
        
        // Then
        let firstArguments = try String(contentsOf: directory.appendingPathComponent("args.1"), encoding: .utf8)
        let firstHook = try String(contentsOf: directory.appendingPathComponent("hook.1"), encoding: .utf8)
        let secondHookExists = FileManager.default.fileExists(atPath: directory.appendingPathComponent("hook.2").path)
        
        #expect(firstArguments.contains(#""command":"/bin/forge hook""#))
        #expect(!firstHook.isEmpty)
        #expect(firstHook != "leaked")
        #expect(!firstArguments.contains(firstHook))
        #expect(!secondHookExists)
    }
    
    @Test("a command's start tells the observer of the call with its command line")
    func commandStartCarriesTheCommandLine() async throws {
        // Given
        let observer = StubToolCallObserver()
        let sut = ClaudeToolHook(toolCalls: observer)
        
        // When
        let reply = await sut.answer(
            [
                "hook_event_name": "PreToolUse",
                "tool_use_id": "toolu_1",
                "tool_name": "Bash",
                "tool_input": ["command": "ls -la"]
            ]
        )
        
        // Then
        #expect(reply == BackendHookReply())
        #expect(
            observer.started == [
                ToolUse(
                    id: "toolu_1",
                    name: "Bash",
                    input: ["command": "ls -la"],
                    command: "ls -la"
                )
            ]
        )
    }
    
    @Test("a call is a subagent's where the hook names one, and a type alone is the turn's own agent's")
    func subagentsCallIsToldApart() async throws {
        // Given
        let observer = StubToolCallObserver()
        let sut = ClaudeToolHook(toolCalls: observer)
        var typed: [String: JSONValue] = Self.payload("PreToolUse", tool: "Bash", input: ["command": "ls"])
        
        typed["agent_type"] = "reviewer"
        
        var named = typed
        
        named["agent_id"] = "a364878795bd71fc0"
        
        // When
        _ = await sut.answer(.object(typed))
        _ = await sut.answer(.object(named))
        
        // Then
        #expect(observer.started.map(\.isSubagents) == [false, true])
    }
    
    @Test(
        "the observer's decision is written as claude's permission decision",
        arguments: [
            (ToolDecision.allow, "allow", String?.none),
            (ToolDecision.deny(reason: "not here"), "deny", "not here")
        ]
    )
    func decisionIsWrittenAsPermissionDecision(decision: ToolDecision, spelling: String, reason: String?) async throws {
        // Given
        let sut = ClaudeToolHook(toolCalls: StubToolCallObserver(decision: decision))
        
        // When
        let reply = await sut.answer(Self.payload("PreToolUse", tool: "Bash", input: ["command": "ls"]))
        
        // Then
        let output = try Self.json(reply.output)["hookSpecificOutput"]
        
        #expect(reply.exitCode == 0)
        #expect(output?["hookEventName"]?.stringValue == "PreToolUse")
        #expect(output?["permissionDecision"]?.stringValue == spelling)
        #expect(output?["permissionDecisionReason"]?.stringValue == reason)
    }
    
    @Test("an observer that fails at a start denies the tool and stops the turn")
    func failureAtStartDeniesAndStops() async throws {
        // Given
        let sut = ClaudeToolHook(toolCalls: StubToolCallObserver(failure: BackendProtocolViolation("no")))
        
        // When
        let reply = await sut.answer(Self.payload("PreToolUse", tool: "Bash", input: ["command": "ls"]))
        
        // Then
        let output = try Self.json(reply.output)
        
        #expect(reply.exitCode == 0)
        #expect(output["continue"] == .bool(false))
        #expect(output["stopReason"]?.stringValue == "no")
        #expect(output["hookSpecificOutput"]?["permissionDecision"]?.stringValue == "deny")
    }
    
    @Test("a tool's end tells the observer what the tool returned")
    func endCarriesTheResponse() async throws {
        // Given
        let observer = StubToolCallObserver()
        let sut = ClaudeToolHook(toolCalls: observer)
        var text: [String: JSONValue] = Self.payload("PostToolUse", tool: "Read", input: ["file_path": "/tmp/a.txt"])
        var object: [String: JSONValue] = Self.payload("PostToolUse", tool: "Bash", input: ["command": "ls"])
        
        text["tool_response"] = "contents"
        object["tool_response"] = ["stdout": "a", "stderr": ""]
        
        // When
        let reply = await sut.answer(.object(text))
        _ = await sut.answer(.object(object))
        
        // Then
        #expect(reply == BackendHookReply())
        #expect(
            observer.ended.map(\.outcome) == [
                ToolOutcome(output: "contents"),
                ToolOutcome(output: #"{"stderr":"","stdout":"a"}"#)
            ]
        )
    }
    
    @Test(
        "what a call's end adds is the hook's context, under the event it answers",
        arguments: ["PostToolUse", "PostToolUseFailure"]
    )
    func contextGoesWithTheEnd(event: String) async throws {
        // Given
        let observer = StubToolCallObserver(adding: ["toolu_1": "a word"])
        let sut = ClaudeToolHook(toolCalls: observer)
        
        // When
        let reply = await sut.answer(Self.payload(event, tool: "Bash", input: ["command": "ls"]))
        
        // Then
        #expect(try Self.json(reply.output) == ["hookSpecificOutput": [
            "hookEventName": .string(event), "additionalContext": "a word"
        ]])
        #expect(reply.exitCode == 0)
        #expect(observer.contextLimits == [10_000])
    }
    
    @Test("what a denied call's end adds goes with the denial")
    func contextGoesWithTheDenial() async throws {
        // Given
        let observer = StubToolCallObserver(decision: .deny(reason: "not here"), adding: ["toolu_1": "a word"])
        let sut = ClaudeToolHook(toolCalls: observer)
        
        // When
        let reply = await sut.answer(Self.payload("PreToolUse", tool: "Bash", input: ["command": "ls"]))
        
        // Then
        #expect(try Self.json(reply.output) == ["hookSpecificOutput": [
            "hookEventName": "PreToolUse", "permissionDecision": "deny",
            "permissionDecisionReason": "not here", "additionalContext": "a word"
        ]])
        #expect(observer.contextLimits == [10_000])
    }
    
    @Test("a tool's failure tells the observer of a failed end with the error")
    func failureCarriesTheError() async throws {
        // Given
        let observer = StubToolCallObserver()
        let sut = ClaudeToolHook(toolCalls: observer)
        var payload: [String: JSONValue] = Self.payload("PostToolUseFailure", tool: "Bash", input: ["command": "false"])
        
        payload["error"] = "exit 1"
        
        // When
        _ = await sut.answer(.object(payload))
        
        // Then
        #expect(observer.ended.map(\.outcome) == [ToolOutcome(status: .failed, output: "exit 1")])
    }
    
    @Test("an observer that fails at an end stops the turn")
    func failureAtEndStops() async throws {
        // Given
        let sut = ClaudeToolHook(toolCalls: StubToolCallObserver(failure: BackendProtocolViolation("no")))
        
        // When
        let reply = await sut.answer(Self.payload("PostToolUse", tool: "Bash", input: ["command": "ls"]))
        
        // Then
        let output = try Self.json(reply.output)
        
        #expect(reply.exitCode == 0)
        #expect(output["continue"] == .bool(false))
        #expect(output["stopReason"]?.stringValue == "no")
    }
    
    @Test("an input that names no tool call blocks, as does an event Forge set no hook at")
    func malformedInputBlocks() async throws {
        // Given
        let sut = ClaudeToolHook(toolCalls: StubToolCallObserver())
        
        // When
        let nameless = await sut.answer(["hook_event_name": "PreToolUse"])
        let unknown = await sut.answer(Self.payload("Stop", tool: "Bash", input: [:]))
        
        // Then
        #expect(nameless.exitCode == 2)
        #expect(unknown.exitCode == 2)
    }
    
    // MARK: - Public
    // MARK: - Private
    private static func json(_ text: String) throws -> JSONValue {
        try JSONDecoder().decode(JSONValue.self, from: Data(text.utf8))
    }
    
    private static func payload(_ event: String, tool: String, input: JSONValue) -> JSONValue {
        .object(payload(event, tool: tool, input: input))
    }
    
    private static func payload(_ event: String, tool: String, input: JSONValue) -> [String: JSONValue] {
        [
            "hook_event_name": .string(event),
            "tool_use_id": "toolu_1",
            "tool_name": .string(tool),
            "tool_input": input
        ]
    }
}
