//
//  AntigravityDirectory.swift
//  Forge
//
//  Created by JSilver on 12/31/26.
//

import Foundation

/// The folder one agy process is given beside its own, since agy takes the
/// definition of an agent, and hooks, from a workspace alone. It is one the agent works
/// in, so nothing in it can be written.
struct AntigravityDirectory: Sendable {
    // MARK: - Property
    private let url: URL
    
    var path: String { url.path }
    
    // MARK: - Initializer
    init(name: String, agent: AntigravityAgent?, hooks: JSONValue? = nil) throws {
        self.url = FileManager.default.temporaryDirectory
            .appendingPathComponent("forge-agy-\(name)", isDirectory: true)
        
        // A forge that ended mid-turn left its own there, which cannot be written.
        remove()
        
        do {
            let settings = url.appendingPathComponent(".agents", isDirectory: true)
            let agents = settings.appendingPathComponent("agents", isDirectory: true)
            
            try FileManager.default.createDirectory(
                at: agents,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            
            if let agent {
                try Data(agent.definition.utf8).write(to: agents.appendingPathComponent("\(agent.rawValue).md"))
            }
            
            if let hooks { try Data(hooks.text().utf8).write(to: settings.appendingPathComponent("hooks.json")) }
            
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
