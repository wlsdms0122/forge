//
//  BackendAttachmentTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/25/26.
//

import Foundation
import Testing
@testable import Forge

@Suite("Backend attachment Tests")
struct BackendAttachmentTests {
    // MARK: - Property
    private static let claude = ClaudeBackend()
    private static let codex = CodexBackend()
    private static let openAI = AgentLoopBackend(transport: StubChatTransport([]))
    
    // MARK: - Initializer
    // MARK: - Test
    @Test("a backend takes the kinds the reference says it does and refuses every other", arguments: [
        (claude as any Backend, [AttachmentKind.png, .jpeg, .gif, .webP, .tiff, .heic, .bmp, .pdf]),
        (codex, [.png, .jpeg, .gif, .webP, .tiff]),
        (openAI, [.png, .jpeg, .gif, .webP])
    ])
    func backendTakesItsKinds(sut: any Backend, taken: [AttachmentKind]) {
        for kind in AttachmentKind.allCases {
            // Given
            let attachment = Forge.Attachment(path: "file", data: AttachmentSample.data(of: kind))
            
            // When
            let isTaken = (try? sut.validate([attachment])) != nil
            
            // Then
            #expect(isTaken == taken.contains(kind), "\(kind)")
        }
    }
    
    @Test("a refusal says the file, its kind and the backend, whichever of the files it is", arguments: [
        (codex as any Backend, AttachmentSample.pdf, "PDF", "codex-cli"),
        (openAI, AttachmentSample.tiff, "TIFF", "openai-compat"),
        (claude, AttachmentSample.text, "unknown", "claude-cli")
    ])
    func refusalSaysWhatItRefuses(sut: any Backend, data: Data, kind: String, backend: String) {
        // Given
        let attachments = [
            Forge.Attachment(path: "first.png", data: AttachmentSample.png),
            Forge.Attachment(path: "doc/second", data: data)
        ]
        
        // When
        let refusal = #expect(throws: BackendAttachmentUnsupported.self) { try sut.validate(attachments) }
        
        // Then
        #expect(refusal?.message.hasPrefix("attachment 'doc/second' is of kind \(kind), and \(backend) takes PNG, ") == true)
    }
    
    @Test("a backend that says nothing of attachments refuses one and takes none")
    func plainBackendRefusesAnyAttachment() {
        // Given
        let sut = StubBackend()
        
        // When
        let refusal = #expect(throws: BackendAttachmentUnsupported.self) {
            try sut.validate([Forge.Attachment(path: "a.png", data: AttachmentSample.png)])
        }
        
        // Then
        #expect(refusal?.message.contains("a.png") == true)
        #expect(throws: Never.self) { try sut.validate([Forge.Attachment]()) }
    }
    
    // MARK: - Public
    // MARK: - Private
}
