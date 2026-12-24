//
//  Attachment.swift
//  Forge
//
//  Created by JSilver on 12/25/26.
//

import Foundation

/// A file a turn's prompt goes with, as the `agent` step read it.
struct Attachment: Sendable, Equatable {
    // MARK: - Property
    /// The path the workflow names the file by.
    let path: String
    let kind: AttachmentKind
    let data: Data
    
    // MARK: - Initializer
    init(path: String, data: Data) {
        self.path = path
        self.kind = AttachmentKind(of: data)
        self.data = data
    }
    
    // MARK: - Public
    // MARK: - Private
}
