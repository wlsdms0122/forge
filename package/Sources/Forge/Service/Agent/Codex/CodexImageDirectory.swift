//
//  CodexImageDirectory.swift
//  Forge
//
//  Created by JSilver on 12/25/26.
//

import Foundation

/// The files a turn's attachments stand in while codex runs it, since codex
/// takes an image by its path. This user alone can read them.
struct CodexImageDirectory: Sendable {
    // MARK: - Property
    let paths: [String]
    
    private let url: URL
    
    // MARK: - Initializer
    init(holding attachments: [Attachment]) throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("forge-codex-\(UUID().uuidString)", isDirectory: true)
        
        try FileManager.default.createDirectory(
            at: url,
            withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o700]
        )
        
        do {
            self.paths = try attachments.enumerated().map { index, attachment in
                let file = url.appendingPathComponent("\(index + 1).\(attachment.kind.rawValue.lowercased())")
                
                try attachment.data.write(to: file, options: .withoutOverwriting)
                try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
                
                return file.path
            }
        } catch {
            try? FileManager.default.removeItem(at: url)
            
            throw error
        }
        
        self.url = url
    }
    
    // MARK: - Public
    func remove() {
        try? FileManager.default.removeItem(at: url)
    }
    
    // MARK: - Private
}
