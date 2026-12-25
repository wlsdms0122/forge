//
//  BackendCancellationTests.swift
//  ForgeTests
//
//  Created by JSilver on 8/8/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("BackendCancellation Tests", .exclusive(.stubURLProtocol))
struct BackendCancellationTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("cancellation mid-run is classified as cancellation, not abnormal exit")
    func claudeInFlightCancellationIsNotNonzeroExit() async throws {
        // Given
        let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("claude-cancel-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let executable = directory.appendingPathComponent("fakeclaude")
        try "#!/bin/sh\nsleep 5\n".write(to: executable, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
        let backend = ClaudeBackend(executable: executable.path)
        let agent = try Agent(model: "anthropic:m")
        let task = Task<BackendResponse, Error> {
            try await backend.invoke(AgentInvocation(id: "t", agent: agent, prompt: "go"))
        }
        try await Task.sleep(for: .milliseconds(300))
        task.cancel()
        do {
            
            // When
            _ = try await task.value
            
            // Then
            Issue.record("expected a cancellation throw")
        } catch is CancellationError {
        } catch {
            Issue.record("in-flight cancel surfaced as \(type(of: error)), not CancellationError: would be mis-logged agent.nonzero_exit")
        }
    }
    
    @Test("cancellation of the openai-compatible backend follows the same classification")
    func openAICompatibleCancellationIsNotNonzeroExit() async throws {
        // Given
        StubURLProtocol.failure = URLError(.cancelled)
        defer { StubURLProtocol.failure = nil }
        let transport = OpenAICompatibleTransport(
            baseURL: URL(string: "http://localhost:11434/v1")!,
            session: StubURLProtocol.session())
        do {
            _ = try await transport.complete(
                messages: [ChatMessage(role: .user, content: "hi")],
                tools: [], model: "m", jsonMode: false)
            
        // When
            
            // Then
            Issue.record("expected a cancellation throw")
        } catch is CancellationError {
        } catch {
            Issue.record("cancelled request surfaced as \(type(of: error)), not CancellationError: would be mis-logged agent.nonzero_exit")
        }
    }
    
    // MARK: - Public
    // MARK: - Private
}
