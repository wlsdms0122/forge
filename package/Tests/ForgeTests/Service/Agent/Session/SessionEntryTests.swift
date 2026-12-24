//
//  SessionEntryTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/24/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("SessionEntry Tests")
struct SessionEntryTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("an entry holds nothing that was said in the session, its summary or the messages its backend keeps")
    func entryHoldsNothingThatWasSaid() throws {
        // Given
        let conversation = AgentLoopSession(messages: [ChatMessage(role: .user, content: "secret-prompt")])
        let sut = try Self.entry(
            handle: AgentLoopBackend(transport: StubChatTransport([])).record(of: conversation),
            summary: "secret-summary"
        )
        
        // When
        let shown = String(decoding: try JSONEncoder().encode(sut.json()), as: UTF8.self)
        
        // Then
        #expect(!shown.contains("secret"), "\(shown)")
    }
    
    @Test("an entry shows the id its backend finds the conversation by")
    func entryShowsTheConversationID() throws {
        // Given
        let sut = try Self.entry(handle: ["session_id": "S-1", "turn_index": 1, "established": true])
        
        // When
        let shown = try sut.json()
        
        // Then
        #expect(shown["handle"] == ["session_id": "S-1", "turn_index": 1, "established": true])
    }
    
    // MARK: - Public
    // MARK: - Private
    private static func entry(handle: JSONValue, summary: String? = nil) throws -> SessionEntry {
        SessionEntry(
            name: try SessionName("kept"),
            record: SessionRecord(
                provider: "local",
                handle: handle,
                model: nil,
                permission: nil,
                createdAt: "2026-12-24T09:00:00Z",
                usedAt: "2026-12-24T09:00:00Z",
                turns: 1,
                compact: .automatic,
                compactMode: .automatic,
                summary: summary
            ),
            holder: nil,
            waiting: 0
        )
    }
}
