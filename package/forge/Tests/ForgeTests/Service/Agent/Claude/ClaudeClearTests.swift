//
//  ClaudeClearTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/29/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("Claude Clear Tests")
struct ClaudeClearTests {
    // MARK: - Property
    private static let cleared = """
        {"type":"conversation_reset","new_conversation_id":"M-1","trigger":"clear","session_id":"S-1"}
        {"type":"system","subtype":"init","session_id":"S-2"}
        {"type":"result","subtype":"success","is_error":false,"result":"","session_id":"S-2","usage":{"input_tokens":0,"output_tokens":0}}
        """
    private static let moved = """
        {"type":"assistant","message":{"content":[{"type":"text","text":"hi"}],"usage":{"input_tokens":7,"output_tokens":1}},"session_id":"S-2"}
        {"type":"result","subtype":"success","is_error":false,"result":"hi","session_id":"S-2","usage":{"input_tokens":7,"output_tokens":1}}
        """
    
    private let temporary = TemporaryDirectory("claude-clear")
    
    // MARK: - Initializer
    // MARK: - Lifecycle
    // MARK: - Test
    @Test("a turn that clears leaves the session in the conversation claude opened")
    func turnThatClearsLeavesTheSessionInTheNewConversation() async throws {
        // Given
        let executable = try fakeClaude(in: try temporary.make("cleared"), frames: Self.cleared)
        let sut = ClaudeBackend(executable: executable.path)
        let session = ClaudeSession(sessionID: "S-1", turnIndex: 3, established: true)
        
        // When
        let response = try await sut.invoke(Self.invocation("/clear", in: session))
        
        // Then
        #expect(response.isCleared)
        #expect(response.text.isEmpty)
        #expect(response.contextTokens == nil)
        #expect(session.sessionID == "S-2")
        #expect(session.turnIndex == 0)
        #expect(session.established)
    }
    
    @Test("a turn that ends under another id goes on under it without being cleared")
    func turnThatEndsUnderAnotherIDGoesOnUnderIt() async throws {
        // Given
        let executable = try fakeClaude(in: try temporary.make("moved"), frames: Self.moved)
        let sut = ClaudeBackend(executable: executable.path)
        let session = ClaudeSession(sessionID: "S-1", turnIndex: 3, established: true)
        
        // When
        let response = try await sut.invoke(Self.invocation("hello", in: session))
        
        // Then
        #expect(!response.isCleared)
        #expect(session.sessionID == "S-2")
        #expect(session.turnIndex == 4)
    }
    
    // MARK: - Public
    // MARK: - Private
    private static func invocation(_ prompt: String, in session: ClaudeSession) throws -> AgentInvocation {
        AgentInvocation(id: "clear", agent: try Agent(model: "claude:haiku"), prompt: prompt, session: session)
    }
    
    /// A claude that answers with the frames.
    private func fakeClaude(in directory: URL, frames: String) throws -> URL {
        let executable = directory.appendingPathComponent("fakeclaude")
        let output = directory.appendingPathComponent("frames")
        
        try frames.write(to: output, atomically: true, encoding: .utf8)
        try "#!/bin/sh\ncat \"\(output.path)\"\n".write(to: executable, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
        
        return executable
    }
}
