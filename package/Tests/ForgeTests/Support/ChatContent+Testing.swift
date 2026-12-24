//
//  ChatContent+Testing.swift
//  ForgeTests
//
//  Created by JSilver on 12/25/26.
//

@testable import Forge

extension ChatContent {
    /// What a content without attachments says; nil for one with them.
    var plainText: String? {
        guard case let .text(text) = self else { return nil }
        
        return text
    }
}
