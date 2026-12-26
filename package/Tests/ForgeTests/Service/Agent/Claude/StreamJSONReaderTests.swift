//
//  StreamJSONReaderTests.swift
//  ForgeTests
//
//  Created by JSilver on 8/8/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("StreamJSONReader Tests")
struct StreamJSONReaderTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("a result's usage keeps the input apart from the cache")
    func resultUsageKeepsInputApartFromCache() throws {
        // Given
        let sut = StreamJSON.Reader()
        
        // When
        sut.feed(
            line: #"{"type":"result","result":"done","usage":{"input_tokens":6,"output_tokens":348,"cache_creation_input_tokens":123828,"cache_read_input_tokens":176855}}"#,
            at: .fixture
        )
        
        // Then
        let usage = try #require(sut.snapshot().usage)
        
        #expect(usage.agentUsage == AgentUsage(
            inputTokens: 6,
            outputTokens: 348,
            cacheWriteTokens: 123_828,
            cacheReadTokens: 176_855
        ))
    }
    
    @Test("a call's record tells its tool and its command line, a subagent's call among them")
    func callRecordTellsOfTheCall() {
        // Given
        let sut = StreamJSON.Reader()
        
        // When
        sut.feed(
            line: #"{"type":"assistant","message":{"content":[{"type":"tool_use","id":"t1","name":"Agent","input":{"subagent_type":"Explore","prompt":"look"}}]}}"#,
            at: .fixture
        )
        sut.feed(
            line: #"{"type":"assistant","parent_tool_use_id":"t1","message":{"content":[{"type":"tool_use","id":"t2","name":"Bash","input":{"command":"ls"}}]}}"#,
            at: .fixture
        )
        sut.feed(
            line: #"{"type":"assistant","message":{"content":[{"type":"tool_use","id":"t3","name":"Read","input":{"file_path":"/tmp/a"}}]}}"#,
            at: .fixture
        )
        
        // Then
        let events = sut.snapshot().toolEvents
        
        #expect(events.map(\.name) == ["Agent", "Bash", "Read"])
        #expect(events.map(\.command) == [nil, "ls", nil])
        #expect(events.map(\.isSubagents) == [false, true, false])
    }
    
    @Test("what a subagent wrote is not the answer of a turn whose result has none")
    func subagentsTextIsNotTheAnswer() {
        // Given
        let sut = StreamJSON.Reader()
        
        // When
        sut.feed(
            line: #"{"type":"assistant","parent_tool_use_id":null,"message":{"content":[{"type":"text","text":"mine"}]}}"#,
            at: .fixture
        )
        sut.feed(
            line: #"{"type":"assistant","parent_tool_use_id":"t1","message":{"content":[{"type":"text","text":"the subagent's"}]}}"#,
            at: .fixture
        )
        sut.feed(line: #"{"type":"result","result":""}"#, at: .fixture)
        
        // Then
        #expect(sut.snapshot().finalText == "mine")
    }
    
    @Test("a turn is told as it is read: each text claude wrote, and each call's start and end")
    func turnIsToldAsItIsRead() {
        // Given
        let events = OrderedCollector<AgentTurnEvent>()
        let sut = StreamJSON.Reader { event in events.append(event) }
        let use = ToolUse(id: "t1", name: "Bash", input: ["command": "ls"], command: "ls")
        
        // When
        sut.feed(
            line: #"{"type":"assistant","message":{"content":[{"type":"text","text":"let me look"},{"type":"tool_use","id":"t1","name":"Bash","input":{"command":"ls"}}]}}"#,
            at: .fixture
        )
        let started = events.elements
        sut.feed(
            line: #"{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"t1","content":"no such file","is_error":true}]}}"#,
            at: .fixture
        )
        sut.feed(line: #"{"type":"assistant","message":{"content":[{"type":"text","text":"nothing"}]}}"#, at: .fixture)
        sut.feed(line: #"{"type":"result","result":"nothing"}"#, at: .fixture)
        
        // Then
        #expect(started == [.message("let me look"), .toolStarted(use)])
        #expect(
            Array(events.elements.dropFirst(2)) == [
                .toolEnded(use, ToolOutcome(status: .failed, output: "no such file")),
                .message("nothing")
            ],
            "the result repeats the message, so the answer is told once"
        )
    }
    
    @Test("what a subagent wrote is no message of the turn, and its calls are the turn's")
    func subagentsTextIsNoMessage() {
        // Given
        let events = OrderedCollector<AgentTurnEvent>()
        let sut = StreamJSON.Reader { event in events.append(event) }
        
        // When
        sut.feed(
            line: #"{"type":"assistant","parent_tool_use_id":"t1","message":{"content":[{"type":"text","text":"looking"},{"type":"tool_use","id":"t2","name":"Read","input":{}}]}}"#,
            at: .fixture
        )
        
        // Then
        #expect(events.elements == [.toolStarted(ToolUse(id: "t2", name: "Read", input: [:], isSubagents: true))])
        #expect(sut.snapshot().toolEvents.map(\.id) == ["t2"])
    }
    
    @Test("an answer claude gives as its result alone is told as a message, each where it came")
    func resultAloneIsToldAsAMessage() {
        // Given
        let events = OrderedCollector<AgentTurnEvent>()
        let sut = StreamJSON.Reader { event in events.append(event) }
        
        // When
        sut.feed(line: #"{"type":"assistant","message":{"content":[{"type":"text","text":"waiting"}]}}"#, at: .fixture)
        sut.feed(line: #"{"type":"result","result":"waiting"}"#, at: .fixture)
        sut.feed(line: #"{"type":"result","result":"waiting"}"#, at: .fixture)
        sut.feed(line: #"{"type":"assistant","message":{"content":[{"type":"text","text":"done"}]}}"#, at: .fixture)
        sut.feed(line: #"{"type":"result","result":""}"#, at: .fixture)
        
        // Then
        #expect(events.elements == [.message("waiting"), .message("waiting"), .message("done")])
        #expect(sut.snapshot().finalText == "done")
    }
    
    @Test("the conversation's size is what the turn's last request read in, cached or not, and answered")
    func contextIsTheLastRequestAndItsAnswer() {
        // Given
        let sut = StreamJSON.Reader()
        
        // When
        sut.feed(
            line: #"{"type":"assistant","message":{"content":[],"usage":{"input_tokens":4,"cache_creation_input_tokens":42006,"cache_read_input_tokens":14040,"output_tokens":9}}}"#,
            at: .fixture
        )
        sut.feed(
            line: #"{"type":"assistant","message":{"content":[{"type":"text","text":"done"}],"usage":{"input_tokens":2,"cache_creation_input_tokens":518,"cache_read_input_tokens":56046,"output_tokens":6}}}"#,
            at: .fixture
        )
        
        // Then
        #expect(sut.snapshot().contextTokens == 56572)
        #expect(sut.snapshot().sawCompaction == false)
    }
    
    @Test("the answer's size is the result's count of the last request, which a message is written before")
    func answerIsCountedByTheResult() {
        // Given
        let sut = StreamJSON.Reader()
        
        // When
        sut.feed(
            line: #"{"type":"assistant","message":{"content":[{"type":"text","text":"done"}],"usage":{"input_tokens":2,"cache_creation_input_tokens":4184,"cache_read_input_tokens":5904,"output_tokens":4}}}"#,
            at: .fixture
        )
        sut.feed(
            line: #"{"type":"result","result":"done","usage":{"input_tokens":4,"cache_creation_input_tokens":7573,"cache_read_input_tokens":8419,"output_tokens":797,"iterations":[{"type":"message","input_tokens":2,"output_tokens":720,"cache_read_input_tokens":5904,"cache_creation_input_tokens":4184}]}}"#,
            at: .fixture
        )
        
        // Then
        #expect(sut.snapshot().contextTokens == 10_810)
    }
    
    @Test("a result after a compact boundary does not measure the conversation the cut replaced")
    func resultAfterACompactBoundaryIsNotTheSize() {
        // Given
        let sut = StreamJSON.Reader()
        
        // When
        sut.feed(line: #"{"type":"system","subtype":"compact_boundary"}"#, at: .fixture)
        sut.feed(
            line: #"{"type":"result","result":"","usage":{"input_tokens":0,"iterations":[{"type":"message","input_tokens":56000,"output_tokens":3300}]}}"#,
            at: .fixture
        )
        
        // Then
        #expect(sut.snapshot().contextTokens == nil)
    }
    
    @Test("a compact boundary in the stream marks the turn as compacted")
    func compactBoundaryMarksCompaction() {
        // Given
        let sut = StreamJSON.Reader()
        
        // When
        sut.feed(
            line: #"{"type":"system","subtype":"compact_boundary","compact_metadata":{"trigger":"auto","pre_tokens":56211,"post_tokens":7006}}"#,
            at: .fixture
        )
        
        // Then
        #expect(sut.snapshot().sawCompaction)
        #expect(sut.snapshot().contextTokens == nil)
    }
    
    @Test("what a request before a compact boundary read is not the size after it")
    func usageBeforeACompactBoundaryIsNotTheSize() {
        // Given
        let sut = StreamJSON.Reader()
        
        // When
        sut.feed(
            line: #"{"type":"assistant","message":{"content":[],"usage":{"input_tokens":56000}}}"#,
            at: .fixture
        )
        sut.feed(line: #"{"type":"system","subtype":"compact_boundary"}"#, at: .fixture)
        
        // Then
        #expect(sut.snapshot().contextTokens == nil)
    }
    
    @Test("a request after a compact boundary measures the size again")
    func usageAfterACompactBoundaryIsTheSize() {
        // Given
        let sut = StreamJSON.Reader()
        
        // When
        sut.feed(line: #"{"type":"system","subtype":"compact_boundary"}"#, at: .fixture)
        sut.feed(
            line: #"{"type":"assistant","message":{"content":[],"usage":{"input_tokens":24800}}}"#,
            at: .fixture
        )
        
        // Then
        #expect(sut.snapshot().contextTokens == 24800)
    }
    
    @Test("a subagent's request is not the conversation's size")
    func subagentRequestIsNotTheSize() {
        // Given
        let sut = StreamJSON.Reader()
        
        // When
        sut.feed(
            line: #"{"type":"assistant","parent_tool_use_id":null,"message":{"content":[],"usage":{"input_tokens":2,"cache_read_input_tokens":22261}}}"#,
            at: .fixture
        )
        sut.feed(
            line: #"{"type":"assistant","parent_tool_use_id":"toolu_1","message":{"content":[],"usage":{"input_tokens":2,"cache_creation_input_tokens":14650}}}"#,
            at: .fixture
        )
        
        // Then
        #expect(sut.snapshot().contextTokens == 22263)
    }
    
    @Test("a message that read nothing in leaves the size as it was")
    func messageThatReadNothingLeavesTheSize() {
        // Given
        let sut = StreamJSON.Reader()
        
        // When
        sut.feed(
            line: #"{"type":"assistant","message":{"model":"<synthetic>","content":[{"type":"text","text":"Error: No messages to compact"}],"usage":{"input_tokens":0,"output_tokens":0}}}"#,
            at: .fixture
        )
        
        // Then
        #expect(sut.snapshot().contextTokens == nil)
    }
    
    @Test("a turn's usage is the count by model since the last result where claude gives one")
    func usageIsTheCountByModelSinceTheLastResult() throws {
        // Given
        let sut = StreamJSON.Reader()
        
        // When
        sut.feed(
            line: #"{"type":"result","result":"","usage":{"input_tokens":0,"output_tokens":0},"model_usage_since_last_result":{"haiku":{"inputTokens":2160,"outputTokens":1094,"cacheReadInputTokens":25988,"cacheCreationInputTokens":3683},"opus":{"inputTokens":10,"outputTokens":6,"cacheReadInputTokens":12,"cacheCreationInputTokens":17}}}"#,
            at: .fixture
        )
        sut.feed(line: #"{"type":"result","result":"done","usage":{"input_tokens":4,"output_tokens":13}}"#, at: .fixture)
        
        // Then
        let usage = try #require(sut.snapshot().usage)
        
        #expect(usage.agentUsage == AgentUsage(
            inputTokens: 2170,
            outputTokens: 1100,
            cacheWriteTokens: 3700,
            cacheReadTokens: 26000
        ))
    }
    
    @Test("a turn's usage is the result's own where claude counts none by model")
    func usageIsTheResultsOwnWithoutACountByModel() throws {
        // Given
        let sut = StreamJSON.Reader()
        
        // When
        sut.feed(
            line: #"{"type":"result","result":"hi","usage":{"input_tokens":4,"output_tokens":13},"model_usage_since_last_result":{}}"#,
            at: .fixture
        )
        
        // Then
        let usage = try #require(sut.snapshot().usage)
        
        #expect(usage.inputTokens == 4)
        #expect(usage.outputTokens == 13)
    }
    
    @Test("tool use and result each carry their own timestamp")
    func toolUseAndToolResultGetSeparateTimestamps() {
        // Given
        let reader = StreamJSON.Reader()
        let firstAt = Date(timeIntervalSince1970: 1_000)
        let secondAt = Date(timeIntervalSince1970: 1_000.5)
        let thirdAt = Date(timeIntervalSince1970: 1_002)
        let fourthAt = Date(timeIntervalSince1970: 1_003)
        reader.feed(line: #"{"type":"system","subtype":"init"}"#, at: firstAt)
        reader.feed(
            line: #"{"type":"assistant","message":{"content":[{"type":"tool_use","id":"tu_1","name":"Read","input":{"file_path":"/x"}},{"type":"tool_use","id":"tu_2","name":"Bash","input":{"command":"ls"}}]}}"#,
            at: secondAt
        )
        reader.feed(
            line: #"{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"tu_2","content":"file1\nfile2","is_error":false}]}}"#,
            at: thirdAt
        )
        reader.feed(
            line: #"{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"tu_1","content":"hello","is_error":false}]}}"#,
            at: fourthAt
        )
        reader.feed(line: #"{"type":"result","result":"done"}"#, at: fourthAt)
        let snapshot = reader.snapshot()
        
        // When
        
        // Then
        #expect(snapshot.finalText == "done")
        #expect(snapshot.toolEvents.count == 2)
        let read = snapshot.toolEvents[0]
        #expect(read.name == "Read")
        #expect(read.startedAt == secondAt)
        #expect(read.completedAt == fourthAt)
        #expect(read.durationMs == 2500)
        #expect(read.result == "hello")
        let bash = snapshot.toolEvents[1]
        #expect(bash.name == "Bash")
        #expect(bash.startedAt == secondAt)
        #expect(bash.completedAt == thirdAt)
        #expect(bash.durationMs == 1500)
    }
    
    @Test("the start time is when the turn arrived")
    func startedAtReflectsTurnArrival() {
        // Given
        let reader = StreamJSON.Reader()
        let bootAt = Date(timeIntervalSince1970: 1_000)
        let secondAt = Date(timeIntervalSince1970: 1_005)
        reader.feed(
            line: #"{"type":"assistant","message":{"content":[{"type":"tool_use","id":"a","name":"Read","input":{}}]}}"#,
            at: bootAt
        )
        reader.feed(
            line: #"{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"a","content":"ok"}]}}"#,
            at: bootAt
        )
        reader.feed(
            line: #"{"type":"assistant","message":{"content":[{"type":"tool_use","id":"b","name":"Bash","input":{}}]}}"#,
            at: secondAt
        )
        let snapshot = reader.snapshot()
        
        // When
        
        // Then
        #expect(snapshot.toolEvents.count == 2)
        #expect(snapshot.toolEvents[0].startedAt == bootAt)
        #expect(snapshot.toolEvents[1].startedAt == secondAt)
        let gap = snapshot.toolEvents[1].startedAt!.timeIntervalSince(snapshot.toolEvents[0].startedAt!)
        #expect(abs(gap - 5.0) < 0.001, "gap=\(gap)")
    }
    
    @Test("batch parsing also splits CRLF into lines")
    func batchParseSplitsCRLFLines() {
        // Given
        let lines = [
            #"{"type":"assistant","message":{"content":[{"type":"text","text":"hi"}]}}"#,
            #"{"type":"result","result":"end"}"#
        ]
        let parsed = StreamJSON.parse(lines.joined(separator: "\r\n"))
        
        // When
        
        // Then
        #expect(parsed.finalText == "end", "CRLF-joined stream-json lines must be split and parsed: \(parsed.finalText)")
    }
    
    @Test("batch parsing has no arrival times: those come only from the stream")
    func batchParseHasNoTimestamps() {
        // Given
        let raw = #"""
        {"type":"assistant","message":{"content":[{"type":"tool_use","id":"x","name":"Read","input":{}}]}}
        {"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"x","content":"r"}]}}
        {"type":"result","result":"end"}
        """#
        let parsed = StreamJSON.parse(raw)
        
        // When
        
        // Then
        #expect(parsed.toolEvents.count == 1)
        #expect(parsed.toolEvents[0].startedAt == nil)
        #expect(parsed.toolEvents[0].completedAt == nil)
        #expect(parsed.toolEvents[0].durationMs == nil)
    }
    
    @Test("a broken frame is counted, not repaired")
    func invalidUTF8FrameIsCountedNotRepaired() {
        // Given
        let sut = StreamJSON.Reader()
        var frame = Data(#"{"type":"result","result":"ok-"#.utf8)
        frame.append(0xFF)
        frame.append(contentsOf: Data(#""}"#.utf8))
        
        // When
        sut.feed(frame: frame, at: .fixture)
        
        // Then
        #expect(sut.snapshot().malformedLineCount == 1)
        #expect(sut.snapshot().finalText.isEmpty)
    }
    
    // MARK: - Public
    // MARK: - Private
}
