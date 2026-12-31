//
//  AntigravityStreamReaderTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/31/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("AntigravityStreamReader Tests")
struct AntigravityStreamReaderTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("the answer is what was said after the last call, and each text is told whole")
    func answerFollowsTheLastCall() {
        // Given
        let events = OrderedCollector<AgentTurnEvent>()
        let sut = AntigravityStreamReader { event in events.append(event) }
        
        // When
        feed(sut, [
            #""step_index":1,"state":"ACTIVE","step_type":"agent_response","text_delta":"I will ""#,
            #""step_index":1,"state":"DONE","step_type":"agent_response","text_delta":"look.\n""#,
            call(2, "ACTIVE", "echo one"),
            call(2, "DONE", "echo one", output: "Command exited with code 0.\\n\\nCommand output:\\none"),
            #""step_index":3,"state":"DONE","step_type":"agent_response","text_delta":"line\n\nend\n""#
        ])
        
        // Then
        let use = ToolUse(id: "2", name: "run_command", input: ["CommandLine": "echo one"], command: "echo one")
        #expect(sut.snapshot().finalText == "line\n\nend")
        #expect(
            events.elements == [
                .message("I will look."),
                .toolStarted(use),
                .toolEnded(use, ToolOutcome(output: "Command exited with code 0.\n\nCommand output:\none")),
                .message("line\n\nend")
            ]
        )
    }
    
    @Test("a call fails where agy says so, where its command does and where it never ended", arguments: [
        (#","error":{"type":"TOOL_ERROR","message":"refused"}"#, "ERROR", "refused"),
        (#","output":"Command exited with code 3.\n\nCommand output:\nx""#, "DONE", "Command exited with code 3.\n\nCommand output:\nx"),
        (#","output":"Duration: 25s\nCommand exited with code 1.\n\nx""#, "DONE", "Duration: 25s\nCommand exited with code 1.\n\nx"),
        ("", "ACTIVE", ToolOutcome.unended)
    ])
    func failedCall(ending: String, state: String, result: String) {
        // Given
        let sut = AntigravityStreamReader()
        
        // When
        feed(sut, [
            #""step_index":1,"state":"\#(state)","step_type":"tool","tool_name":"run_command","tool_info":{"name":"run_command","parameters":{"CommandLine":"x"}\#(ending)}"#
        ])
        
        // Then
        let event = sut.snapshot().toolEvents.first
        #expect(event?.isError == true)
        #expect(event?.result == result)
    }
    
    @Test("a subagent is a call by its tool's name")
    func subagentIsACall() {
        // Given
        let sut = AntigravityStreamReader()
        
        // When
        feed(sut, [
            #""step_index":4,"state":"ACTIVE","step_type":"subagent","tool_name":"invoke_subagent","subagent_info":{"subagents":[{"role":"r"}]}"#,
            #""step_index":4,"state":"DONE","step_type":"subagent","tool_name":"invoke_subagent","subagent_info":{"subagents":[{"role":"r"}]}"#
        ])
        
        // Then
        let result = sut.snapshot()
        #expect(result.toolEvents.map(\.name) == ["invoke_subagent"])
        #expect(result.toolEvents.first?.input == #"{"subagents":[{"role":"r"}]}"#)
        #expect(result.toolEvents.first?.isError == false)
    }
    
    @Test("a turn uses what each of its requests did, and the last one tells the size")
    func usageAddsUp() {
        // Given
        let sut = AntigravityStreamReader()
        
        // When
        feed(sut, [answer(1, input: 100, cached: 0, output: 10), answer(3, input: 20, cached: 100, output: 5)])
        
        // Then
        let result = sut.snapshot()
        #expect(result.usage?.inputTokens == 120)
        #expect(result.usage?.cacheReadTokens == 100)
        #expect(result.usage?.outputTokens == 15)
        #expect(result.contextTokens == 125)
    }
    
    @Test("a checkpoint is a compaction where it read the conversation, and the size is then unknown", arguments: [
        (130, true, nil as Int?),
        (6, false, 110)
    ])
    func checkpoint(read: Int, isCompaction: Bool, size: Int?) {
        // Given
        let sut = AntigravityStreamReader()
        
        // When
        feed(sut, [
            answer(1, input: 100, cached: 0, output: 10),
            #""step_index":2,"state":"DONE","step_type":"checkpoint","usage":{"input_tokens":\#(read),"output_tokens":7}"#
        ])
        
        // Then
        #expect(sut.snapshot().sawCompaction == isCompaction)
        #expect(sut.snapshot().contextTokens == size)
        #expect(sut.snapshot().finalText == "a")
    }
    
    // MARK: - Public
    // MARK: - Private
    private func feed(_ reader: AntigravityStreamReader, _ steps: [String]) {
        for step in steps {
            reader.feed(frame: Data(#"{"event":"step_update","step_update":{\#(step)}}"#.utf8), at: Date())
        }
    }
    
    private func call(_ index: Int, _ state: String, _ command: String, output: String? = nil) -> String {
        let output = output.map { output in #","output":"\#(output)""# } ?? ""
        
        return #""step_index":\#(index),"state":"\#(state)","step_type":"tool","tool_name":"run_command","tool_info":{"name":"run_command","parameters":{"CommandLine":"\#(command)"}\#(output)}"#
    }
    
    private func answer(_ index: Int, input: Int, cached: Int, output: Int) -> String {
        #""step_index":\#(index),"state":"DONE","step_type":"agent_response","text_delta":"a\n","usage":{"input_tokens":\#(input),"output_tokens":\#(output),"cache_read_tokens":\#(cached)}"#
    }
}
