//
//  ChatContent.swift
//  Forge
//
//  Created by JSilver on 12/25/26.
//

import Foundation

/// What a message says: a text, or a text among parts of other kinds.
enum ChatContent: Sendable, Equatable, Codable {
    case text(String)
    case parts([ChatContentPart])
    
    // MARK: - Property
    // MARK: - Initializer
    /// A prompt, with the images it goes with after it.
    init(_ prompt: String, attachments: [Attachment]) {
        guard !attachments.isEmpty else {
            self = .text(prompt)
            
            return
        }
        
        let images = attachments.map { attachment in
            ChatContentPart.imageURL(
                "data:\(attachment.kind.mediaType);base64,\(attachment.data.base64EncodedString())"
            )
        }
        
        self = .parts([.text(prompt)] + images)
    }
    
    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        
        if let text = try? container.decode(String.self) {
            self = .text(text)
        } else {
            self = .parts(try container.decode([ChatContentPart].self))
        }
    }
    
    // MARK: - Public
    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        
        switch self {
        case let .text(text): try container.encode(text)
        case let .parts(parts): try container.encode(parts)
        }
    }
    
    // MARK: - Private
}
