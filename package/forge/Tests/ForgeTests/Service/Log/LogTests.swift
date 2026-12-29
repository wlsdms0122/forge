//
//  LogTests.swift
//  ForgeTests
//
//  Created by JSilver on 8/8/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("Log Tests")
struct LogTests {
    private struct OfflineBackend: Backend {
        func invoke(_ invocation: AgentInvocation) async throws -> BackendResponse {
            throw BackendUnavailable("offline")
        }
    }
    
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("Crossing the threshold pushes the first record into rotation file .1 and main starts fresh")
    func sizeBasedRotation() async throws {
        // Given
        let temporary = TemporaryDirectory("log-rotate")
        let logURL = try temporary.file("forge.log.jsonl")
        let log = Log()
        await log.setSink(logURL)
        await log.setMaxBytes(200)
        
        // When
        await log.append("test.one", ["marker": "first"], category: "t")
        await log.append("test.two", ["marker": "second"], category: "t")
        
        // Then
        let rotated = logURL.appendingPathExtension("1")
        #expect(FileManager.default.fileExists(atPath: rotated.path), "rotation file .1 must be created when the threshold is exceeded")
        let mainRaw = try String(contentsOf: logURL, encoding: .utf8)
        let rotatedRaw = try String(contentsOf: rotated, encoding: .utf8)
        #expect(rotatedRaw.contains("first"), "the first record must be pushed into rotation file .1")
        #expect(mainRaw.contains("second"), "the second record must be in the fresh main file")
        #expect(!mainRaw.contains("first"), "after rotation, main starts over empty")
    }
    
    @Test("With a threshold of 0, no rotation happens and writes continue in one file")
    func rotationDisabled() async throws {
        // Given
        let temporary = TemporaryDirectory("log-no-rotate")
        let logURL = try temporary.file("forge.log.jsonl")
        let log = Log()
        await log.setSink(logURL)
        await log.setMaxBytes(0)
        
        // When
        await log.append("test.one", ["marker": "first"], category: "t")
        await log.append("test.two", ["marker": "second"], category: "t")
        
        // Then
        let rotated = logURL.appendingPathExtension("1")
        #expect(!FileManager.default.fileExists(atPath: rotated.path), ".1 must not be created when rotation is disabled")
        let mainRaw = try String(contentsOf: logURL, encoding: .utf8)
        #expect(mainRaw.contains("first") && mainRaw.contains("second"), "both records must remain in the same file")
    }
    
    @Test("The snapshotted log context carries over intact into a detached task", .exclusive(.logSink))
    func agentEventSnapshotCrossesDetachedTaskBoundary() async throws {
        // Given
        let metadata: LogPayload = ["run_id": "wf-context", "workflow_name": "review"]
        
        // When
        let records = try await LogSinkCapture.capture("log-agent-context") { capture in
            let context = await LogContext.adoptRun(
                runID: "wf-context", parentRootID: nil, parentNodeID: nil
            ) {
                await LogContext.$parameters.withValue(["ticket": .string("T-1")]) {
                    LogContext.$metadata.withValue(metadata) {
                        AgentEventLogContext.current
                    }
                }
            }
            await Task.detached {
                await AgentEventLog.tool(
                    invocationID: "invocation",
                    model: "codex",
                    turn: 0,
                    sequence: 0,
                    name: "Bash",
                    input: "pwd",
                    result: "ok",
                    isError: false,
                    context: context)
            }.value
            
            return capture.records(runID: "wf-context")
        }
        
        // Then
        let record = try #require(records.first)
        #expect(record.rootID == "wf-context")
        #expect(record.nodeID == "wf-context")
        #expect(record.parameters["ticket"] == .string("T-1"))
        #expect(record.payload["run_id"] == .string("wf-context"))
    }
    
    @Test("Even when the backend fails, the agent's model remains in agent.error", .exclusive(.logSink))
    func failedInvocationLogsAgentModel() async throws {
        // Given
        let logging = LoggingInterceptor()
        let executor = AgentExecutor(
            preInterceptors: [logging],
            errorInterceptors: [logging])
        let invocation = AgentInvocation(
            id: "translated-failure",
            agent: try Agent(model: "local:qwen3:8b"),
            prompt: "hello")
        
        // When
        let records = try await LogSinkCapture.capture("log-translated-failure") { capture in
            do {
                _ = try await executor.run(invocation, on: OfflineBackend())
                Issue.record("backend failure should propagate")
            } catch is BackendUnavailable {}
            
            return capture.records(kind: "agent.error")
        }
        
        // Then
        let payload = try #require(records.first?.payload)
        #expect(payload["model"] == .string("local:qwen3:8b"))
        #expect(payload["model_resolution"] == .string("specific"))
    }
    
    // MARK: - Public
    // MARK: - Private
}
