//
//  AgentLoopAttachmentTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/25/26.
//

import Foundation
import Testing
@testable import Forge

@Suite("AgentLoop attachment Tests")
struct AgentLoopAttachmentTests {
    // MARK: - Property
    private static let shot = Forge.Attachment(path: "shot", data: AttachmentSample.webP)
    private static let shotURL = "data:image/webp;base64,\(AttachmentSample.webP.base64EncodedString())"
    
    // MARK: - Initializer
    // MARK: - Test
    @Test("a turn with attachments is a message of the prompt and an image_url each, sent again with the turn after it")
    func attachmentsArePartsOfTheMessage() async throws {
        // Given
        let transport = StubChatTransport([ChatCompletion(text: "seen")])
        let sut = AgentLoopBackend(transport: transport)
        let session = sut.openSession()
        
        // When
        _ = try await sut.invoke(Self.invocation("what is this?", attachments: [Self.shot], in: session))
        _ = try await sut.invoke(Self.invocation("and now?", in: session))
        
        // Then
        let messages = await transport.lastMessages
        
        #expect(
            messages.map(\.content) == [
                .parts([.text("what is this?"), .imageURL(Self.shotURL)]),
                .text("seen"),
                .text("and now?")
            ]
        )
    }
    
    @Test("the endpoint reads a message of parts as an array and one of text as a string")
    func requestWritesPartsAsAnArray() throws {
        // Given
        let messages = [
            ChatMessage(role: .user, content: ChatContent("look", attachments: [Self.shot])),
            ChatMessage(role: .user, content: "go")
        ]
        
        // When
        let body = OpenAICompatibleTransport.requestBody(model: "m", messages: messages, tools: [], jsonMode: false)
        
        // Then
        let sut = try JSONDecoder().decode(
            JSONValue.self,
            from: try JSONSerialization.data(withJSONObject: body)
        )
        
        #expect(
            sut["messages"] == [
                [
                    "role": "user",
                    "content": [
                        ["type": "text", "text": "look"],
                        ["type": "image_url", "image_url": ["url": .string(Self.shotURL)]]
                    ]
                ],
                ["role": "user", "content": "go"]
            ]
        )
    }
    
    @Test("a session's record holds its attachments and brings them back, and writes a message without one as a text")
    func recordKeepsAttachments() throws {
        // Given
        let sut = AgentLoopBackend(transport: StubChatTransport([]))
        let messages = [
            ChatMessage(role: .user, content: ChatContent("look", attachments: [Self.shot])),
            ChatMessage(role: .assistant, content: "seen")
        ]
        
        // When
        let record = try sut.record(of: AgentLoopSession(messages: messages))
        let restored = try sut.session(from: record) as? AgentLoopSession
        
        // Then
        #expect(restored?.messages == messages)
        #expect(
            record[AgentLoopBackend.messagesKey] == [
                [
                    "role": "user",
                    "content": [
                        ["type": "text", "text": "look"],
                        ["type": "image_url", "image_url": ["url": .string(Self.shotURL)]]
                    ],
                    "tool_calls": []
                ],
                ["role": "assistant", "content": "seen", "tool_calls": []]
            ]
        )
    }
    
    // MARK: - Public
    // MARK: - Private
    private static func invocation(
        _ prompt: String,
        attachments: [Forge.Attachment] = [],
        in session: any BackendSession
    ) throws -> AgentInvocation {
        AgentInvocation(
            id: UUID().uuidString,
            agent: try Agent(model: "local:m"),
            prompt: prompt,
            attachments: attachments,
            session: session
        )
    }
}
