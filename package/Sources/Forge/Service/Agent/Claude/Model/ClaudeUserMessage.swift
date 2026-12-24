//
//  ClaudeUserMessage.swift
//  Forge
//
//  Created by JSilver on 12/25/26.
//

import Foundation

/// A prompt and its attachments as claude reads them from its `stream-json` input.
struct ClaudeUserMessage: Sendable, Equatable {
    // MARK: - Property
    let prompt: String
    let attachments: [Attachment]
    
    // MARK: - Initializer
    // MARK: - Public
    /// The message on the one line it is written on.
    func line() throws -> String {
        let blocks = attachments.map(Self.block) + [["type": "text", "text": .string(prompt)]]
        let message: JSONValue = ["type": "user", "message": ["role": "user", "content": .array(blocks)]]
        
        return try message.text() + "\n"
    }
    
    // MARK: - Private
    private static func block(of attachment: Attachment) -> JSONValue {
        [
            "type": attachment.kind == .pdf ? "document" : "image",
            "source": [
                "type": "base64",
                "media_type": .string(attachment.kind.mediaType),
                "data": .string(attachment.data.base64EncodedString())
            ]
        ]
    }
}
