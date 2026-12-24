//
//  ClaudeAttachmentTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/25/26.
//

import Foundation
import Testing
@testable import Forge

@Suite("Claude attachment Tests")
struct ClaudeAttachmentTests {
    // MARK: - Property
    private let temporary = TemporaryDirectory("claude-attachment")
    
    // MARK: - Initializer
    // MARK: - Test
    @Test("a turn with attachments hands claude one user message on stdin, the files before the prompt")
    func attachmentsGoByStdin() async throws {
        // Given
        let home = try temporary.make("attached")
        let sut = ClaudeBackend(executable: try fakeClaude(in: home).path)
        let attachments = [
            Forge.Attachment(path: "a", data: AttachmentSample.jpeg),
            Forge.Attachment(path: "b", data: AttachmentSample.pdf)
        ]
        
        // When
        let response = try await sut.invoke(Self.invocation("what is /this?\nsay", attachments: attachments))
        
        // Then
        let arguments = try read("arguments", in: home).split(separator: "\n").map(String.init)
        let input = try read("stdin", in: home)
        let message = try JSONDecoder().decode(JSONValue.self, from: Data(input.utf8))
        
        #expect(response.text == "seen")
        #expect(arguments.prefix(3) == ["--print", "--input-format", "stream-json"])
        #expect(!arguments.contains("-p"))
        #expect(input.split(separator: "\n").count == 1)
        #expect(
            message == [
                "type": "user",
                "message": [
                    "role": "user",
                    "content": [
                        [
                            "type": "image",
                            "source": [
                                "type": "base64",
                                "media_type": "image/jpeg",
                                "data": .string(AttachmentSample.jpeg.base64EncodedString())
                            ]
                        ],
                        [
                            "type": "document",
                            "source": [
                                "type": "base64",
                                "media_type": "application/pdf",
                                "data": .string(AttachmentSample.pdf.base64EncodedString())
                            ]
                        ],
                        ["type": "text", "text": "what is /this?\nsay"]
                    ]
                ]
            ]
        )
    }
    
    @Test("a turn without attachments hands claude its prompt as an argument and nothing on stdin")
    func plainPromptGoesAsAnArgument() async throws {
        // Given
        let home = try temporary.make("plain")
        let sut = ClaudeBackend(executable: try fakeClaude(in: home).path)
        
        // When
        _ = try await sut.invoke(Self.invocation("hello"))
        
        // Then
        let arguments = try read("arguments", in: home).split(separator: "\n").map(String.init)
        
        #expect(arguments.prefix(3) == ["--print", "-p", "hello"])
        #expect(!arguments.contains("--input-format"))
        #expect(try read("stdin", in: home).isEmpty)
    }
    
    // MARK: - Public
    // MARK: - Private
    private static func invocation(_ prompt: String, attachments: [Forge.Attachment] = []) throws -> AgentInvocation {
        AgentInvocation(id: "t", agent: try Agent(model: "claude:haiku"), prompt: prompt, attachments: attachments)
    }
    
    /// A claude that keeps what it was called with and what it read, and answers.
    private func fakeClaude(in home: URL) throws -> URL {
        let executable = home.appendingPathComponent("fakeclaude")
        let script = """
        #!/bin/sh
        home=$(dirname "$0")
        printf '%s\\n' "$@" > "$home/arguments"
        cat > "$home/stdin"
        echo '{"type":"result","subtype":"success","is_error":false,"result":"seen"}'
        """
        
        try script.write(to: executable, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
        
        return executable
    }
    
    private func read(_ name: String, in home: URL) throws -> String {
        try String(contentsOf: home.appendingPathComponent(name), encoding: .utf8)
    }
}
