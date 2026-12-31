//
//  BackendKind.swift
//  Forge
//
//  Created by JSilver on 10/25/26.
//

import Foundation

/// The backends a provider's `kind` can name in `config.toml`.
package enum BackendKind: String, CaseIterable, Sendable {
    case claude
    case codex
    case antigravity = "agy"
    case openAICompatible = "openai-compat"
    
    // MARK: - Property
    /// The kinds of file a turn may go with on the backend.
    var attachmentKinds: [AttachmentKind] {
        switch self {
        case .claude: [.png, .jpeg, .gif, .webP, .tiff, .heic, .bmp, .pdf]
        case .codex: [.png, .jpeg, .gif, .webP, .tiff]
        case .antigravity: []
        case .openAICompatible: [.png, .jpeg, .gif, .webP]
        }
    }
    
    // MARK: - Initializer
    // MARK: - Public
    /// Refuses the first attachment of a kind the backend does not take.
    func validate(_ attachments: [Attachment]) throws {
        guard
            let refused = attachments.first(where: { attachment in !attachmentKinds.contains(attachment.kind) })
        else {
            return
        }
        
        let taken = attachmentKinds.isEmpty ? "none" : attachmentKinds.map(\.rawValue).joined(separator: ", ")
        
        throw BackendAttachmentUnsupported(
            "attachment '\(refused.path)' is of kind \(refused.kind.rawValue), and \(rawValue) takes \(taken)"
        )
    }
    
    // MARK: - Private
}
