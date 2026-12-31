//
//  AntigravityDirectoryTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/31/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("AntigravityDirectory Tests")
struct AntigravityDirectoryTests {
    // MARK: - Property
    private let temporary = TemporaryDirectory("agy-directory")
    
    // MARK: - Initializer
    // MARK: - Test
    @Test("identical agent and hooks resolve to the same read-only folder")
    func identicalContentSharesOneFolder() throws {
        // Given
        let root = try temporary.make("shared")
        defer { Self.clean(root) }
        let hooks = AntigravityToolHook.declaration(running: "/bin/forge hook")
        
        // When
        let first = try AntigravityDirectory(agent: .read, hooks: hooks, root: root)
        let second = try AntigravityDirectory(agent: .read, hooks: hooks, root: root)
        
        // Then
        #expect(first.path == second.path)
        let attributes = try FileManager.default.attributesOfItem(atPath: first.path)
        let permissions = (attributes[.posixPermissions] as? NSNumber)?.intValue
        #expect(permissions == 0o500)
    }
    
    @Test("different agent, hook presence, or forge binary paths resolve to distinct folders")
    func distinctContentUsesDistinctFolders() throws {
        // Given
        let root = try temporary.make("distinct")
        defer { Self.clean(root) }
        let hooksA = AntigravityToolHook.declaration(running: "/opt/v1/forge hook")
        let hooksB = AntigravityToolHook.declaration(running: "/opt/v2/forge hook")
        
        // When
        let readOnly = try AntigravityDirectory(agent: .read, hooks: nil, root: root)
        let writeOnly = try AntigravityDirectory(agent: .write, hooks: nil, root: root)
        let readWithA = try AntigravityDirectory(agent: .read, hooks: hooksA, root: root)
        let readWithB = try AntigravityDirectory(agent: .read, hooks: hooksB, root: root)
        let hooksOnly = try AntigravityDirectory(agent: nil, hooks: hooksA, root: root)
        
        // Then
        let paths = [readOnly.path, writeOnly.path, readWithA.path, readWithB.path, hooksOnly.path]
        #expect(Set(paths).count == 5)
    }
    
    @Test("concurrent creation converges on one intact folder with no staging leftovers")
    func concurrentCreationConvergesCleanly() async throws {
        // Given
        let root = try temporary.make("concurrent")
        defer { Self.clean(root) }
        let hooks = AntigravityToolHook.declaration(running: "/bin/forge hook")
        
        // When
        let paths = try await withThrowingTaskGroup(of: String.self) { group in
            for _ in 0..<12 {
                group.addTask {
                    try AntigravityDirectory(agent: .read, hooks: hooks, root: root).path
                }
            }
            
            var collected: [String] = []
            
            for try await path in group { collected.append(path) }
            
            return collected
        }
        
        // Then
        #expect(Set(paths).count == 1)
        let entries = try FileManager.default.contentsOfDirectory(atPath: root.path)
        #expect(entries.count == 1)
    }
    
    @Test("a folder cleaned wholly or partly by the system is rebuilt intact")
    func cleanedOrPartialFolderIsRebuilt() throws {
        // Given
        let root = try temporary.make("rebuilt")
        defer { Self.clean(root) }
        let hooks = AntigravityToolHook.declaration(running: "/bin/forge hook")
        let initial = try AntigravityDirectory(agent: .read, hooks: hooks, root: root)
        let targetURL = URL(fileURLWithPath: initial.path)
        let hooksFile = targetURL.appendingPathComponent(".agents/hooks.json")
        
        // Remove one file inside the read-only folder as a system cleaner would.
        Self.unlock(targetURL)
        try FileManager.default.removeItem(at: hooksFile)
        
        // When
        let repaired = try AntigravityDirectory(agent: .read, hooks: hooks, root: root)
        
        // Then
        #expect(repaired.path == initial.path)
        #expect(FileManager.default.fileExists(atPath: hooksFile.path))
        
        // Remove the entire folder and recreate it.
        Self.clean(targetURL)
        let recreated = try AntigravityDirectory(agent: .read, hooks: hooks, root: root)
        #expect(recreated.path == initial.path)
        #expect(FileManager.default.fileExists(atPath: hooksFile.path))
    }
    
    @Test("a symlink planted at the target path is replaced without touching its destination")
    func plantedSymlinkIsReplacedSafely() throws {
        // Given
        let root = try temporary.make("symlink")
        defer { Self.clean(root) }
        let hooks = AntigravityToolHook.declaration(running: "/bin/forge hook")
        let initial = try AntigravityDirectory(agent: .read, hooks: hooks, root: root)
        let targetURL = URL(fileURLWithPath: initial.path)
        let decoy = root.appendingPathComponent("decoy", isDirectory: true)
        try FileManager.default.createDirectory(at: decoy, withIntermediateDirectories: true)
        let sentinel = decoy.appendingPathComponent("keep.txt")
        try Data("untouched".utf8).write(to: sentinel)
        
        Self.clean(targetURL)
        try FileManager.default.createSymbolicLink(at: targetURL, withDestinationURL: decoy)
        
        // When
        let sut = try AntigravityDirectory(agent: .read, hooks: hooks, root: root)
        
        // Then
        #expect(sut.path == initial.path)
        #expect(try String(contentsOf: sentinel, encoding: .utf8) == "untouched")
        #expect(FileManager.default.fileExists(atPath: targetURL.appendingPathComponent(".agents/hooks.json").path))
    }
    
    @Test("a folder somebody else could write is made anew, and what a link in it leads to is left as it was")
    func writableFolderIsMadeAnew() throws {
        // Given
        let root = try temporary.make("writable")
        defer { Self.clean(root) }
        let made = try AntigravityDirectory(agent: .read, root: root)
        let folder = URL(fileURLWithPath: made.path)
        let outside = root.appendingPathComponent("outside", isDirectory: true)
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: false)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: outside.path)
        Self.unlock(folder)
        try FileManager.default.createSymbolicLink(
            at: folder.appendingPathComponent(".agents/skills"),
            withDestinationURL: outside
        )
        
        // When
        let sut = try AntigravityDirectory(agent: .read, root: root)
        
        // Then
        let entries = try FileManager.default.subpathsOfDirectory(atPath: sut.path)
        let permissions = try FileManager.default.attributesOfItem(atPath: outside.path)[.posixPermissions] as? Int
        #expect(sut.path == made.path)
        #expect(Set(entries) == [".agents", ".agents/agents", ".agents/agents/forge-read.md"])
        #expect(permissions == 0o555)
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.path).count == 2)
    }
    
    // MARK: - Public
    // MARK: - Private
    private static func unlock(_ url: URL) {
        let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.isDirectoryKey])
        let items = [url] + (enumerator?.compactMap { item in item as? URL } ?? [])
        
        for item in items {
            let isDirectory = (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
            try? FileManager.default.setAttributes([.posixPermissions: isDirectory ? 0o700 : 0o600], ofItemAtPath: item.path)
        }
    }
    
    private static func clean(_ url: URL) {
        unlock(url)
        try? FileManager.default.removeItem(at: url)
    }
}
