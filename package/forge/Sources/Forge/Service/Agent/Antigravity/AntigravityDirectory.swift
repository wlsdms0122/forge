//
//  AntigravityDirectory.swift
//  Forge
//
//  Created by JSilver on 12/31/26.
//

import CryptoKit
import Foundation

/// The folder an agy process is given beside its own, since agy takes the
/// definition of an agent, and hooks, from a workspace alone. It is one the
/// agent works in, so nothing in it can be written. Its name is of what it
/// holds, so every process given the same has the same path, which agy sends the
/// model ahead of the conversation, and none can remove it from under another.
struct AntigravityDirectory: Sendable {
    // MARK: - Property
    private let url: URL
    
    var path: String { url.path }
    
    // MARK: - Initializer
    init(
        agent: AntigravityAgent?,
        hooks: JSONValue? = nil,
        root: URL = FileManager.default.temporaryDirectory
    ) throws {
        var files: [String: Data] = [:]
        
        if let agent { files[".agents/agents/\(agent.rawValue).md"] = Data(agent.definition.utf8) }
        if let hooks { files[".agents/hooks.json"] = Data(try hooks.text().utf8) }
        
        self.url = root.appendingPathComponent("forge-agy-\(Self.digest(of: files))", isDirectory: true)
        
        if !holds(files) { try place(files) }
    }
    
    // MARK: - Public
    // MARK: - Private
    private static func digest(of files: [String: Data]) -> String {
        var hasher = SHA256()
        
        for (path, data) in files.sorted(by: { left, right in left.key < right.key }) {
            hasher.update(data: Data("\(path)\n\(data.count)\n".utf8))
            hasher.update(data: data)
        }
        
        return hasher.finalize().prefix(12).map { byte in String(format: "%02x", byte) }.joined()
    }
    
    /// Whether the folder has these files and no other, none of which anyone but
    /// this user made or can write.
    private func holds(_ files: [String: Data]) -> Bool {
        guard
            Self.isLocked(url, as: .typeDirectory),
            let entries = try? FileManager.default.subpathsOfDirectory(atPath: url.path)
        else { return false }
        
        let others = entries.filter { entry in !Self.isLocked(url.appendingPathComponent(entry), as: .typeDirectory) }
        
        return Set(others) == Set(files.keys) && files.allSatisfy { path, data in
            let file = url.appendingPathComponent(path)
            
            return Self.isLocked(file, as: .typeRegular) && FileManager.default.contents(atPath: file.path) == data
        }
    }
    
    /// Makes the folder beside its place and moves it there whole, so no process
    /// finds a part of it.
    private func place(_ files: [String: Data]) throws {
        let draft = url.appendingPathExtension(UUID().uuidString)
        
        defer { Self.remove(draft) }
        
        try Self.write(files, to: draft)
        
        do {
            try Self.move(draft, to: url)
        } catch {
            // Another process was first, or what is there lost a file.
            if holds(files) { return }
            
            let broken = url.appendingPathExtension(UUID().uuidString)
            
            try Self.move(url, to: broken)
            Self.remove(broken)
            
            do {
                try Self.move(draft, to: url)
            } catch where holds(files) {}
        }
    }
    
    private static func write(_ files: [String: Data], to folder: URL) throws {
        for (path, data) in files {
            let file = folder.appendingPathComponent(path)
            
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try data.write(to: file)
            try FileManager.default.setAttributes([.posixPermissions: 0o400], ofItemAtPath: file.path)
        }
        
        try setPermissions(0o500, ofFoldersIn: folder)
    }
    
    private static func move(_ source: URL, to target: URL) throws {
        guard rename(source.path, target.path) == 0 else {
            throw CocoaError(.fileWriteUnknown, userInfo: [
                NSFilePathErrorKey: target.path,
                NSUnderlyingErrorKey: POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            ])
        }
    }
    
    private static func remove(_ folder: URL) {
        // What a folder holds can be removed only where the folder can be written.
        try? setPermissions(0o700, ofFoldersIn: folder)
        try? FileManager.default.removeItem(at: folder)
    }
    
    private static func setPermissions(_ permissions: Int, ofFoldersIn root: URL) throws {
        let entries = (try? FileManager.default.subpathsOfDirectory(atPath: root.path)) ?? []
        
        for item in [root] + entries.map({ entry in root.appendingPathComponent(entry) })
            where attributes(of: item)?[.type] as? FileAttributeType == .typeDirectory {
            try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: item.path)
        }
    }
    
    private static func isLocked(_ item: URL, as type: FileAttributeType) -> Bool {
        guard
            let attributes = attributes(of: item),
            let permissions = attributes[.posixPermissions] as? Int
        else { return false }
        
        return attributes[.type] as? FileAttributeType == type
            && attributes[.ownerAccountID] as? Int == Int(getuid())
            && permissions & 0o222 == 0
    }
    
    /// Of the item itself, where it is a link too.
    private static func attributes(of item: URL) -> [FileAttributeKey: Any]? {
        try? FileManager.default.attributesOfItem(atPath: item.path)
    }
}
