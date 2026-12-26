//
//  ClaudeBackendToolCaptureTests.swift
//  ForgeTests
//
//  Created by JSilver on 8/8/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("ClaudeBackendToolCapture Tests")
struct ClaudeBackendToolCaptureTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("a turn's calls are read off its stream with no observer")
    func toolEventsAreReadWithNoObserver() async throws {
        // Given
        let executable = try makeFakeClaude()
        defer { try? FileManager.default.removeItem(at: executable.deletingLastPathComponent()) }
        let backend = ClaudeBackend(executable: executable.path)
        let agent = try Agent(model: "claude:sonnet")
        
        // When
        let result = try await backend.invoke(AgentInvocation(id: "t", agent: agent, prompt: "go"))
        
        // Then
        #expect(result.text == "done")
        #expect(result.toolEvents.count == 1)
        #expect(result.toolEvents.first?.name == "bash")
        #expect(result.usage?["input_tokens"] == 5)
    }
    
    @Test("an observed turn tells the observer of each call's end as its result is read, and that claude is over")
    func observedTurnTellsOfEachResultRead() async throws {
        // Given
        let executable = try makeFakeClaude()
        defer { try? FileManager.default.removeItem(at: executable.deletingLastPathComponent()) }
        let observer = StubToolCallObserver()
        let sut = ClaudeBackend(executable: executable.path, hooks: BackendHookRelay())
        
        // When
        _ = try await sut.invoke(
            AgentInvocation(id: "t", agent: try Agent(model: "claude:sonnet"), prompt: "go", toolCalls: observer)
        )
        
        // Then
        // The reader tells without waiting, so the word may come after the turn.
        for _ in 0 ..< 200 where observer.ended.isEmpty {
            try await Task.sleep(for: .milliseconds(10))
        }
        
        #expect(observer.ended.map(\.use.id) == ["tu1"])
        #expect(observer.ended.map(\.outcome) == [ToolOutcome(output: "hi")])
        #expect(observer.isProcessOver)
    }
    
    @Test("a turn is told the same whether or not its calls are observed", arguments: [true, false])
    func turnIsToldObservedOrNot(isObserved: Bool) async throws {
        // Given
        let executable = try makeFakeClaude()
        defer { try? FileManager.default.removeItem(at: executable.deletingLastPathComponent()) }
        let events = OrderedCollector<AgentTurnEvent>()
        let use = ToolUse(id: "tu1", name: "bash", input: ["command": "echo hi"])
        let sut = ClaudeBackend(executable: executable.path, hooks: BackendHookRelay())
        
        // When
        _ = try await sut.invoke(
            AgentInvocation(
                id: "t",
                agent: try Agent(model: "claude:sonnet"),
                prompt: "go",
                toolCalls: isObserved ? StubToolCallObserver() : nil,
                onEvent: { event in events.append(event) }
            )
        )
        
        // Then
        #expect(events.elements == [.toolStarted(use), .toolEnded(use, ToolOutcome(output: "hi")), .message("done")])
    }
    
    @Test("a refusal longer than a turn's record shows reaches the observer whole")
    func longRefusalReachesTheObserverWhole() async throws {
        // Given
        let refusal = String(repeating: "refused ", count: 100)
        let executable = try makeFakeClaude(toolResult: refusal)
        defer { try? FileManager.default.removeItem(at: executable.deletingLastPathComponent()) }
        let observer = StubToolCallObserver()
        let sut = ClaudeBackend(executable: executable.path, hooks: BackendHookRelay())
        
        // When
        _ = try await sut.invoke(
            AgentInvocation(id: "t", agent: try Agent(model: "claude:sonnet"), prompt: "go", toolCalls: observer)
        )
        
        // Then
        // The reader tells without waiting, so the word may come after the turn.
        for _ in 0 ..< 200 where observer.ended.isEmpty {
            try await Task.sleep(for: .milliseconds(10))
        }
        
        #expect(observer.ended.map(\.outcome.output) == [refusal])
    }
    
    // MARK: - Public
    // MARK: - Private
    private func makeFakeClaude(toolResult: String = "hi") throws -> URL {
        let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("claude-toolcapture-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let executable = directory.appendingPathComponent("fakeclaude")
        let script = """
        #!/bin/sh
        echo '{"type":"assistant","message":{"content":[{"type":"tool_use","id":"tu1","name":"bash","input":{"command":"echo hi"}}]}}'
        echo '{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"tu1","content":"\(toolResult)"}]}}'
        echo '{"type":"result","result":"done","usage":{"input_tokens":5,"output_tokens":3}}'
        """
        try script.write(to: executable, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
        
        return executable
    }
}
