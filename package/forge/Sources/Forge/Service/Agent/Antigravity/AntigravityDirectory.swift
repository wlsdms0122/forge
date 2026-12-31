//
//  AntigravityDirectory.swift
//  Forge
//
//  Created by JSilver on 12/31/26.
//

import Foundation

/// The folder one agy process is given beside its own, since agy takes the
/// definition of an agent from a workspace alone. It is one the agent works
/// in, so nothing in it can be written.
struct AntigravityDirectory: Sendable {
    // MARK: - Property
    private let url: URL
    
    var path: String { url.path }
    
    // MARK: - Initializer
    init(agents: [AntigravityAgent]) throws {
        self.url = FileManager.default.temporaryDirectory
            .appendingPathComponent("forge-agy-\(UUID().uuidString)", isDirectory: true)
        
        do {
            let folder = url.appendingPathComponent(".agents/agents", isDirectory: true)
            
            try FileManager.default.createDirectory(
                at: folder,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            
            for agent in agents {
                try Data(agent.definition.utf8).write(to: folder.appendingPathComponent("\(agent.rawValue).md"))
            }
            
            try setPermissions(folder: 0o500, file: 0o400)
        } catch {
            remove()
            
            throw error
        }
    }
    
    // MARK: - Public
    func remove() {
        // What a folder holds can be removed only where the folder can be written.
        try? setPermissions(folder: 0o700, file: 0o600)
        try? FileManager.default.removeItem(at: url)
    }
    
    // MARK: - Private
    private func setPermissions(folder: Int, file: Int) throws {
        let inner = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.isDirectoryKey])
        
        for item in [url] + (inner?.compactMap { item in item as? URL } ?? []) {
            let isFolder = try item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true
            
            try FileManager.default.setAttributes(
                [.posixPermissions: isFolder ? folder : file],
                ofItemAtPath: item.path
            )
        }
    }
}
