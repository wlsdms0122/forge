//
//  WorkflowLoggerTests.swift
//  ForgeTests
//
//  Created by JSilver on 8/8/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("WorkflowLogger Tests", .exclusive(.logSink))
struct WorkflowLoggerTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("Published workflow events land in the log file in order")
    func eventsAppearInLogFile() async throws {
        // Given
        let bus = WorkflowEventBus()
        let logger = WorkflowLogger(bus: bus)
        let context = WorkflowExecutionContext(
            runID: "wf-test-1", workflowName: "router", origin: .manual)
        
        // When
        let records = try await LogSinkCapture.capture("wflogger-flow") { capture in
            await logger.start()
            await WorkflowExecutionState.$context.withValue(context) {
                await LogContext.$parameters.withValue(["session_id": .string("C123:1745")]) {
                    await bus.publish(WorkflowEvent(kind: .workflowStarted,
                            runID: "wf-test-1", workflowName: "router"))
                    await bus.publish(WorkflowEvent(kind: .stepCompleted,
                            runID: "wf-test-1", workflowName: "router",
                            stepID: "agent", durationMs: 120))
                    await bus.publish(WorkflowEvent(kind: .workflowCompleted,
                            runID: "wf-test-1", workflowName: "router", durationMs: 130))
                }
            }
            let records = try await capture.records(runID: "wf-test-1", awaiting: 3)
            await logger.stop()
            
            return records
        }
        
        // Then
        #expect(records.count == 3, "All three published events should be recorded")
        let started = try #require(records.first)
        #expect(started.kind == "workflow.started")
        #expect(started.payload["workflow_name"] == .string("router"))
        if case let .object(origin) = started.payload["origin"] ?? .null {
            #expect(origin["kind"] == .string("manual"))
        } else {
            Issue.record("origin should be object {kind: manual}")
        }
        #expect(
            started.parameters["session_id"] == .string("C123:1745"),
            "Caller-defined parameters are pinned into the envelope.parameters slot")
        #expect(records[1].kind == "step.completed")
        #expect(records[1].payload["step"] == .string("agent"))
        #expect(records[1].payload["duration_ms"] == .int(120))
        #expect(
            records[1].parameters["session_id"] == .string("C123:1745"),
            "Parameters follow into step.* via automatic TaskLocal fallback")
        #expect(records[2].kind == "workflow.completed")
        #expect(records[2].payload["duration_ms"] == .int(130))
    }
    
    @Test("workflow.started carries the input preview and length")
    func workflowStartedLogsInputPreview() async throws {
        // Given
        let bus = WorkflowEventBus()
        let logger = WorkflowLogger(bus: bus)
        
        // When
        let records = try await LogSinkCapture.capture("wflogger-input") { capture in
            await logger.start()
            await bus.publish(WorkflowEvent(
                kind: .workflowStarted,
                runID: "wf-in", workflowName: "router",
                inputs: ["prompt": .string("hello")]))
            let records = try await capture.records(runID: "wf-in", awaiting: 1)
            await logger.stop()
            
            return records
        }
        
        // Then
        let record = try #require(records.first)
        #expect(record.kind == "workflow.started")
        #expect(record.payload["input_preview"] == .string(#"{"prompt":"hello"}"#))
        #expect(record.payload["input_len"] == .int(18))
        #expect(record.payload["inputs"] == nil)
    }
    
    @Test("a turn's message and a text it was handed are logged by preview and length, and its tool calls are not logged again")
    func messageIsLoggedCutAndToolCallsAreNot() async throws {
        // Given
        let text = String(repeating: "x", count: 2500)
        let bus = WorkflowEventBus()
        let tool: [String: JSONValue] = ["id": "t1", "name": "Bash"]
        let events: [WorkflowEvent] = [
            WorkflowEvent(
                kind: .agentMessage,
                runID: "wf-turn",
                workflowName: "router",
                stepID: "reply",
                text: text
            ),
            WorkflowEvent(
                kind: .agentToolStarted,
                runID: "wf-turn",
                workflowName: "router",
                stepID: "reply",
                tool: tool
            ),
            WorkflowEvent(
                kind: .agentToolEnded,
                runID: "wf-turn",
                workflowName: "router",
                stepID: "reply",
                output: "hi",
                tool: tool,
                status: "succeeded"
            ),
            WorkflowEvent(
                kind: .agentContextAdded,
                runID: "wf-turn",
                workflowName: "router",
                stepID: "reply",
                text: text,
                tool: tool
            ),
            WorkflowEvent(kind: .workflowCompleted, runID: "wf-turn", workflowName: "router")
        ]
        let sut = WorkflowLogger(bus: bus)
        
        // When
        let records = try await LogSinkCapture.capture("wflogger-turn") { capture in
            await sut.start()
            
            for event in events { await bus.publish(event) }
            
            let records = try await capture.records(runID: "wf-turn", awaiting: 3)
            await sut.stop()
            
            return records
        }
        
        // Then
        #expect(records.map(\.kind) == ["agent.message", "agent.context_added", "workflow.completed"])
        
        for record in records.prefix(2) {
            #expect(record.category == "agent")
            #expect(record.payload["step"] == .string("reply"))
            #expect(record.payload["text_preview"] == .string(String(text.prefix(2000))))
            #expect(record.payload["text_len"] == .int(2500))
            #expect(record.payload["text"] == nil)
        }
        
        #expect(records.dropFirst().first?.payload["tool"] == .object(tool))
    }
    
    @Test("Events published after stop() no longer flow into the log")
    func stopUnsubscribes() async throws {
        // Given
        let bus = WorkflowEventBus()
        let logger = WorkflowLogger(bus: bus)
        
        // When
        let (afterStart, afterStop) = try await LogSinkCapture.capture("wflogger-stop") { capture in
            await logger.start()
            await bus.publish(WorkflowEvent(
                kind: .workflowStarted,
                runID: "wf-A", workflowName: "x"
            ))
            let afterStart = try await capture.records(runID: "wf-A", awaiting: 1).count
            await logger.stop()
            await bus.publish(WorkflowEvent(
                kind: .workflowCompleted,
                runID: "wf-A", workflowName: "x"
            ))
            try await Task.sleep(for: .milliseconds(150))
            
            return (afterStart, capture.records(runID: "wf-A").count)
        }
        
        // Then
        #expect(afterStart == 1, "Events after start() should be recorded: at 0 the comparison below is meaningless")
        #expect(afterStop == afterStart, "No new events should flow in after stop()")
    }
    
    // MARK: - Public
    // MARK: - Private
}
