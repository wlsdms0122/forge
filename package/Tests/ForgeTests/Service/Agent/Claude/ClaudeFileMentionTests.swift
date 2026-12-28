//
//  ClaudeFileMentionTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/28/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("Claude File Mention Tests")
struct ClaudeFileMentionTests {
    // MARK: - Property
    private let temporary = TemporaryDirectory("claude-file-mention")
    
    // MARK: - Initializer
    // MARK: - Test
    @Test("claude is told to leave a mentioned file alone, unless the agent sets it otherwise", arguments: [
        ([:], "1"),
        (["CLAUDE_CODE_DISABLE_FILE_MENTIONS": "0"], "0")
    ])
    func claudeIsToldToLeaveFileMentionsAlone(given: [String: String], expected: String) async throws {
        // Given
        let sut = ClaudeBackend(executable: try fakeClaude(in: try temporary.make("mention")).path)
        let agent = try Agent(model: "claude:haiku", environment: given)
        
        // When
        let response = try await sut.invoke(AgentInvocation(id: "mention", agent: agent, prompt: "hello"))
        
        // Then
        #expect(response.text == expected)
    }
    
    // MARK: - Public
    // MARK: - Private
    /// A claude that answers with what it was told of file mentions.
    private func fakeClaude(in directory: URL) throws -> URL {
        let executable = directory.appendingPathComponent("fakeclaude")
        let script = """
        #!/bin/sh
        printf '{"type":"result","subtype":"success","is_error":false,"result":"%s"}\\n' \
            "$CLAUDE_CODE_DISABLE_FILE_MENTIONS"
        """
        
        try script.write(to: executable, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
        
        return executable
    }
}
