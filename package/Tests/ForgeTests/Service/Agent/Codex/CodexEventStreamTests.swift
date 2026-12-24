//
//  CodexEventStreamTests.swift
//  ForgeTests
//
//  Created by JSilver on 8/8/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("CodexEventStream Tests")
struct CodexEventStreamTests {
    private final class CompletedCodexTools: @unchecked Sendable {
        private let lock = NSLock()
        private var values: [(Int, ToolEvent)] = []
        func append(sequence: Int, event: ToolEvent) {
            lock.lock()
            defer { lock.unlock() }
            values.append((sequence, event))
        }
        
        var snapshot: [(Int, ToolEvent)] {
            lock.lock()
            defer { lock.unlock() }
            
            return values
        }
    }
    
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("a cache read beyond the input clamps the input at 0")
    func cacheReadBeyondInputClampsAtZero() {
        // Given
        let raw = #"""
        {"type":"turn.completed","usage":{"input_tokens":100,"cached_input_tokens":500}}
        """#
        
        // When
        let parsed = CodexEventStream.parse(raw)
        
        // Then
        #expect(parsed.usage == AgentUsage(inputTokens: 0, cacheReadTokens: 500))
    }
    
    @Test("parses thread, message, usage, and tool lifecycle")
    func parsesThreadMessageUsageAndToolLifecycle() {
        // Given
        let raw = #"""
        {"type":"thread.started","thread_id":"thread-1"}
        {"type":"item.started","item":{"id":"item-1","type":"command_execution","command":"echo hi","status":"in_progress"}}
        {"type":"item.completed","item":{"id":"item-1","type":"command_execution","command":"echo hi","aggregated_output":"hi","exit_code":0,"status":"completed"}}
        {"type":"item.completed","item":{"id":"item-2","type":"agent_message","text":"done"}}
        {"type":"turn.completed","usage":{"input_tokens":10,"cached_input_tokens":2,"cache_write_input_tokens":1,"output_tokens":3,"reasoning_output_tokens":4}}
        """#
        
        // When
        let sut = CodexEventStream.parse(raw)
        
        // Then
        #expect(sut.threadIdentifier == "thread-1")
        #expect(sut.finalText == "done")
        #expect(sut.usage?["input_tokens"] == 8)
        #expect(sut.usage?["cache_read_tokens"] == 2)
        #expect(sut.usage?["cache_write_tokens"] == 1)
        #expect(sut.usage?["reasoning_output_tokens"] == 4)
        #expect(sut.toolEvents.count == 1)
        #expect(sut.toolEvents.first?.name == "Bash")
        #expect(sut.toolEvents.first?.result == "hi")
        #expect(sut.toolEvents.first?.isError == false)
        #expect(sut.sawThreadStarted)
        #expect(sut.sawAgentMessage)
        #expect(sut.sawTurnCompleted)
        #expect(sut.malformedLineCount == 0)
    }
    
    @Test("a turn that ends on an empty message after a warning item is a successful one")
    func emptyFinalMessageAfterWarningItemIsSuccessful() throws {
        // Given
        let raw = #"""
        {"type":"thread.started","thread_id":"01a20707-d819-75f0-ad2c-3a5ee40d7d1f"}
        {"type":"item.completed","item":{"id":"item_0","type":"error","message":"`[features].multi_agent` is deprecated"}}
        {"type":"item.completed","item":{"id":"item_1","type":"agent_message","text":"Running the command once."}}
        {"type":"item.completed","item":{"id":"item_2","type":"command_execution","command":"/bin/zsh -lc date","aggregated_output":"Mon Nov 23 15:13:16 KST 2026\n","exit_code":0,"status":"completed"}}
        {"type":"item.completed","item":{"id":"item_3","type":"agent_message","text":""}}
        {"type":"turn.completed","usage":{"input_tokens":42458,"cached_input_tokens":21120,"cache_write_input_tokens":0,"output_tokens":79,"reasoning_output_tokens":47}}
        """#
        
        // When
        let sut = CodexEventStream.parse(raw)
        
        // Then
        try CodexBackend.validateSuccessfulProtocol(sut)
        #expect(sut.finalText == "")
        #expect(sut.failure == nil)
        #expect(sut.toolEvents.count == 1)
    }
    
    @Test("accepts unknown events, counting only broken lines")
    func countsMalformedProtocolLinesWithoutRejectingUnknownEvents() {
        // Given
        let raw = #"""
        not-json
        {"type":"future.event","value":1}
        """#
        
        // When
        let sut = CodexEventStream.parse(raw)
        
        // Then
        #expect(sut.malformedLineCount == 1)
    }
    
    @Test("parses failure messages")
    func parsesFailureMessage() {
        // Given
        let raw = #"{"type":"turn.failed","error":{"message":"model overloaded"}}"#
        
        // When
        let sut = CodexEventStream.parse(raw)
        
        // Then
        #expect(sut.failure == "model overloaded")
    }
    
    @Test("completed tools are emitted exactly once during a read")
    func emitsEachCompletedToolOnceWhileReading() {
        // Given
        let completed = CompletedCodexTools()
        let sut = CodexEventStream.Reader { sequence, event in
            completed.append(sequence: sequence, event: event)
        }
        
        // When
        sut.feed(
            line: #"{"type":"item.started","item":{"id":"item-1","type":"command_execution","command":"pwd"}}"#,
            at: .fixture)
        sut.feed(
            line: #"{"type":"item.completed","item":{"id":"item-1","type":"command_execution","command":"pwd","aggregated_output":"/tmp","status":"completed"}}"#,
            at: .fixture)
        sut.feed(
            line: #"{"type":"item.completed","item":{"id":"item-1","type":"command_execution","command":"pwd","aggregated_output":"/tmp","status":"completed"}}"#,
            at: .fixture)
        
        // Then
        #expect(completed.snapshot.count == 1)
        #expect(completed.snapshot.first?.0 == 0)
        #expect(completed.snapshot.first?.1.result == "/tmp")
    }
    
    @Test("parses dynamic tool calls of the current codex surface")
    func parsesDynamicToolCallFromCurrentCodexSurface() {
        // Given
        let raw = #"{"type":"item.completed","item":{"id":"dynamic-1","type":"dynamic_tool_call","tool":"exec","arguments":{"command":"pwd"},"output":"/tmp","status":"completed"}}"#
        
        // When
        let sut = CodexEventStream.parse(raw)
        
        // Then
        #expect(sut.toolEvents.count == 1)
        #expect(sut.toolEvents.first?.name == "exec")
        #expect(sut.toolEvents.first?.input?.contains("pwd") == true)
        #expect(sut.toolEvents.first?.result == "/tmp")
    }
    
    @Test("a call's record holds what its item tells once it is over, and the tool allowed names it by")
    func callRecordHoldsWhatTheCompletedItemTells() {
        // Given
        let raw = #"""
        {"type":"item.started","item":{"id":"item_3","type":"web_search","query":""}}
        {"type":"item.completed","item":{"id":"item_3","type":"web_search","query":"swift 6","results":[{"title":"Swift"}]}}
        {"type":"item.started","item":{"id":"item_4","type":"command_execution","command":"date","status":"in_progress"}}
        {"type":"item.completed","item":{"id":"item_4","type":"command_execution","command":"date","aggregated_output":"now","exit_code":0,"status":"completed"}}
        """#
        
        // When
        let sut = CodexEventStream.parse(raw)
        
        // Then
        #expect(sut.toolEvents.map(\.kind) == [.web, .command])
        #expect(sut.toolEvents.map(\.input) == [#"{"query":"swift 6"}"#, #"{"command":"date"}"#])
        #expect(sut.toolEvents.map(\.command) == [nil, "date"])
        #expect(sut.toolEvents.map(\.result) == [#"[{"title":"Swift"}]"#, "now"])
    }
    
    @Test("a call codex tells of by its name alone is a call of the turn, without an input or a result")
    func namedCallIsACallOfTheTurn() {
        // Given
        let raw = #"""
        {"type":"item.started","item":{"id":"item_0","type":"tool_call","tool":"exec"}}
        {"type":"item.completed","item":{"id":"item_0","type":"tool_call","tool":"exec"}}
        {"type":"item.completed","item":{"id":"item_1","type":"tool_call","tool":"local_shell"}}
        {"type":"item.completed","item":{"id":"item_2","type":"tool_call","tool":"view_image"}}
        """#
        
        // When
        let sut = CodexEventStream.parse(raw)
        
        // Then
        #expect(sut.toolEvents.map(\.name) == ["exec", "local_shell", "view_image"])
        #expect(sut.toolEvents.map(\.kind) == [nil, .command, .filesRead])
        #expect(sut.toolEvents.allSatisfy { event in event.input == nil && event.result.isEmpty && !event.isError })
    }
    
    @Test("a call that reaches a subagent is a delegate, and the end of a subagent is no call")
    func subagentActivityIsADelegate() {
        // Given
        let raw = #"""
        {"type":"item.completed","item":{"id":"item_0","type":"sub_agent_activity","kind":"interacted"}}
        {"type":"item.completed","item":{"id":"item_1","type":"sub_agent_activity","kind":"interrupted"}}
        {"type":"item.completed","item":{"id":"item_2","type":"sub_agent_activity","kind":"completed"}}
        """#
        
        // When
        let sut = CodexEventStream.parse(raw)
        
        // Then
        #expect(sut.toolEvents.map(\.id) == ["item_0", "item_1"])
        #expect(sut.toolEvents.map(\.kind) == [.delegate, .delegate])
    }
    
    @Test("a broken frame is counted as malformed")
    func invalidUTF8FrameIsMalformed() {
        // Given
        let sut = CodexEventStream.Reader()
        var frame = Data(#"{"type":"result","result":"ok-"#.utf8)
        frame.append(0xFF)
        frame.append(contentsOf: Data(#""}"#.utf8))
        
        // When
        sut.feed(frame: frame, at: .fixture)
        
        // Then
        #expect(sut.snapshot().malformedLineCount == 1)
    }
    
    // MARK: - Public
    // MARK: - Private
}
