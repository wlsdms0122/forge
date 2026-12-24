//
//  ClaudeSeveralAnswersTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/24/26.
//

import Foundation
import Testing
@testable import Forge

@Suite("Claude Several Answers Tests")
struct ClaudeSeveralAnswersTests {
    // MARK: - Property
    private static let waiting = """
        {"type":"assistant","message":{"content":[{"type":"text","text":"waiting for the build"}],"usage":{"input_tokens":100}}}
        {"type":"result","subtype":"success","is_error":false,"result":"waiting for the build","usage":{"input_tokens":1,"output_tokens":2},"model_usage_since_last_result":{"haiku":{"inputTokens":10,"outputTokens":20}}}
        """
    private static let failed = """
        {"type":"result","subtype":"success","is_error":true,"result":"API Error: 529 Overloaded","usage":{"input_tokens":0,"output_tokens":0},"model_usage_since_last_result":{}}
        """
    private static let built = """
        {"type":"assistant","message":{"content":[{"type":"text","text":"the build passed"}],"usage":{"input_tokens":150}}}
        {"type":"result","subtype":"success","is_error":false,"result":"the build passed","usage":{"input_tokens":3,"output_tokens":4},"model_usage_since_last_result":{"haiku":{"inputTokens":30,"outputTokens":40}}}
        """

    private let temporary = TemporaryDirectory("claude-several-answers")

    // MARK: - Initializer
    // MARK: - Lifecycle
    // MARK: - Test
    @Test("the turn's value is its last answer, and its usage and size are the whole turn's")
    func lastAnswerIsTheTurnsValue() async throws {
        // Given
        let sut = ClaudeBackend(executable: try fakeClaude("last", frames: [Self.waiting, Self.built]).path)

        // When
        let response = try await sut.invoke(try Self.invocation("last"))

        // Then
        #expect(response.text == "the build passed")
        #expect(response.usage?["input_tokens"] == 40)
        #expect(response.usage?["output_tokens"] == 60)
        #expect(response.contextTokens == 150)
    }

    @Test("an answer that says nothing is not the one before it")
    func emptyLastAnswerIsNotTheOneBefore() async throws {
        // Given
        let silent = #"{"type":"result","subtype":"success","is_error":false,"result":""}"#
        let sut = ClaudeBackend(executable: try fakeClaude("silent", frames: [Self.waiting, silent]).path)

        // When
        let response = try await sut.invoke(try Self.invocation("silent"))

        // Then
        #expect(response.text.isEmpty)
    }

    @Test("each answer before the last leaves a line in the log, cut as the response's preview is", .exclusive(.logSink))
    func earlierAnswersAreLogged() async throws {
        // Given
        let long = String(repeating: "x", count: 2500)
        let second = #"{"type":"result","subtype":"success","is_error":false,"result":"\#(long)"}"#
        let sut = ClaudeBackend(
            executable: try fakeClaude("logged", frames: [Self.waiting, second, Self.failed, Self.built]).path
        )
        let id = UUID().uuidString

        // When
        let records = try await LogSinkCapture.capture("claude-earlier-answers") { capture in
            _ = try await sut.invoke(try Self.invocation(id))

            return capture.records(kind: "agent.interim_response").filter { record in record.payload["id"] == .string(id) }
        }

        // Then
        #expect(records.map { record in record.payload["stdout_preview"] } == [
            .string("waiting for the build"),
            .string(String(repeating: "x", count: 2000)),
            .string("API Error: 529 Overloaded")
        ])
        #expect(records.map { record in record.payload["seq"] } == [.int(0), .int(1), .int(2)])
        #expect(records.map { record in record.payload["is_error"] } == [.bool(false), .bool(false), .bool(true)])
    }

    @Test("a turn of one answer logs none before it", .exclusive(.logSink))
    func oneAnswerLogsNoneBeforeIt() async throws {
        // Given
        let sut = ClaudeBackend(executable: try fakeClaude("one", frames: [Self.built]).path)
        let id = UUID().uuidString

        // When
        let records = try await LogSinkCapture.capture("claude-one-answer") { capture in
            _ = try await sut.invoke(try Self.invocation(id))

            return capture.records(kind: "agent.interim_response").filter { record in record.payload["id"] == .string(id) }
        }

        // Then
        #expect(records.isEmpty)
    }

    @Test("a turn that recovered from a failed answer is its last answer")
    func failedAnswerBeforeAGoodOneDoesNotFailTheTurn() async throws {
        // Given
        let sut = ClaudeBackend(executable: try fakeClaude("recovered", frames: [Self.failed, Self.built]).path)

        // When
        let response = try await sut.invoke(try Self.invocation("recovered"))

        // Then
        #expect(response.text == "the build passed")
    }

    @Test("a turn whose last answer failed fails with it, whatever came before")
    func failedLastAnswerFailsTheTurn() async throws {
        // Given
        let sut = ClaudeBackend(
            executable: try fakeClaude("failed", frames: [Self.waiting, Self.failed], exitCode: 1).path
        )

        // When
        let error = try await #require(throws: BackendNonzeroExit.self) {
            try await sut.invoke(try Self.invocation("failed"))
        }

        // Then
        #expect(error.message.hasSuffix("API Error: 529 Overloaded"), "\(error.message)")
    }

    // MARK: - Private
    private static func invocation(_ id: String) throws -> AgentInvocation {
        AgentInvocation(id: id, agent: try Agent(model: "claude:haiku"), prompt: "build it")
    }

    // A claude that writes the frames and exits as an answer of the kind the last one is makes it.
    private func fakeClaude(_ name: String, frames: [String], exitCode: Int = 0) throws -> URL {
        let directory = try temporary.make(name)
        let executable = directory.appendingPathComponent("fakeclaude")
        let output = directory.appendingPathComponent("frames")
        let script = """
        #!/bin/sh
        cat "\(output.path)"
        exit \(exitCode)
        """

        try frames.joined(separator: "\n").write(to: output, atomically: true, encoding: .utf8)
        try script.write(to: executable, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)

        return executable
    }
}
