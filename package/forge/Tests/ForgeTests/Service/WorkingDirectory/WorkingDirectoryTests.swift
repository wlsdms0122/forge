//
//  WorkingDirectoryTests.swift
//  ForgeTests
//
//  Created by JSilver on 8/8/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("WorkingDirectory Tests")
struct WorkingDirectoryTests {
    // MARK: - Property
    private let temporary = TemporaryDirectory("resource")
    
    // MARK: - Initializer
    // MARK: - Test
    @Test("readInside and all share one rule, so what is listed is what is read")
    func readInsideAndAllShareOneRule() async throws {
        // Given
        let base = try makeBase()
        defer { try? FileManager.default.removeItem(at: base) }
        try write("visible", to: "a.md", in: base)
        try write("shadow", to: ".hidden/x.md", in: base)
        try write("dot", to: ".DS_Store", in: base)
        let sut = WorkingDirectory(directory: base)
        
        // When
        let listed = await sut.all().map(\.path)
        let refusal = await #expect(throws: ResourceError.self) {
            try await sut.readInside(".hidden/x.md")
        }
        
        // Then
        #expect(listed == ["a.md"])
        #expect(try await sut.readInside("a.md") == "visible")
        #expect(refusal?.message.contains("hidden component") == true)
    }
    
    @Test("read takes a path as a shell does: absolute as written, relative under the directory, hidden parts too")
    func readResolvesAsWritten() async throws {
        // Given
        let base = try makeBase()
        defer { try? FileManager.default.removeItem(at: base) }
        let outside = try makeBase()
        defer { try? FileManager.default.removeItem(at: outside) }
        try write("shadow", to: ".hidden/x.md", in: base)
        try write("elsewhere", to: "y.md", in: outside)
        let sut = WorkingDirectory(directory: base)
        
        // When
        let hidden = try await sut.read(".hidden/x.md")
        let absolute = try await sut.read(outside.appendingPathComponent("y.md").path)
        
        // Then
        #expect(hidden == "shadow")
        #expect(absolute == "elsewhere")
    }
    
    @Test("data names its file as read does and hands what is no text")
    func dataHandsWhatIsNoText() async throws {
        // Given
        let base = try makeBase()
        defer { try? FileManager.default.removeItem(at: base) }
        let held = Data([0x89, 0x50, 0xFF, 0x00])
        let file = base.appendingPathComponent("a.png")
        try held.write(to: file)
        try write("shadow", to: ".hidden/x.md", in: base)
        let sut = WorkingDirectory(directory: base)
        
        // When
        let relative = try await sut.data("a.png")
        let absolute = try await sut.data(file.path)
        let hidden = try await sut.data(".hidden/x.md")
        
        // Then
        #expect(relative == held)
        #expect(absolute == held)
        #expect(hidden == Data("shadow".utf8))
        await #expect(throws: ResourceError.self) { try await sut.data("missing.png") }
        await #expect(throws: ResourceError.self) { try await sut.data("sub/../a.png") }
    }
    
    @Test("readInside refuses an absolute path, even one under the directory")
    func readInsideRefusesAnAbsolutePath() async throws {
        // Given
        let base = try makeBase()
        defer { try? FileManager.default.removeItem(at: base) }
        try write("visible", to: "a.md", in: base)
        let sut = WorkingDirectory(directory: base)
        
        // When
        let refusal = await #expect(throws: ResourceError.self) {
            try await sut.readInside(base.appendingPathComponent("a.md").path)
        }
        
        // Then
        #expect(refusal?.message.contains("is absolute") == true)
    }
    
    @Test("A path with a '..' part is refused by read and readInside", arguments: ["../x.md", "a/../a.md"])
    func aClimbingPathIsRefused(path: String) async throws {
        // Given
        let base = try makeBase()
        defer { try? FileManager.default.removeItem(at: base) }
        try write("visible", to: "a.md", in: base)
        let sut = WorkingDirectory(directory: base)
        
        // When
        let read = await #expect(throws: ResourceError.self) { try await sut.read(path) }
        let inside = await #expect(throws: ResourceError.self) { try await sut.readInside(path) }
        
        // Then
        #expect(read?.message.contains("'..' part") == true)
        #expect(inside?.message.contains("'..' part") == true)
    }
    
    @Test("A symlink pointing inside the directory is listed and read")
    func symlinkInsideIsListedAndRead() async throws {
        // Given
        let base = try makeBase()
        defer { try? FileManager.default.removeItem(at: base) }
        try write("real", to: "real.md", in: base)
        try FileManager.default.createSymbolicLink(
            at: base.appendingPathComponent("link.md"),
            withDestinationURL: base.appendingPathComponent("real.md")
        )
        let sut = WorkingDirectory(directory: base)
        
        // When
        let listed = await sut.all().map(\.path)
        
        // Then
        #expect(listed.contains("link.md"))
        #expect(try await sut.readInside("link.md") == "real")
    }
    
    @Test("A symlink leading out of the directory is not listed and refused by readInside")
    func symlinkOutIsRefusedInside() async throws {
        // Given
        let base = try makeBase()
        defer { try? FileManager.default.removeItem(at: base) }
        let outside = try makeBase()
        defer { try? FileManager.default.removeItem(at: outside) }
        try write("elsewhere", to: "y.md", in: outside)
        try FileManager.default.createSymbolicLink(
            at: base.appendingPathComponent("link.md"),
            withDestinationURL: outside.appendingPathComponent("y.md")
        )
        let sut = WorkingDirectory(directory: base)
        
        // When
        let listed = await sut.all().map(\.path)
        let refusal = await #expect(throws: ResourceError.self) {
            try await sut.readInside("link.md")
        }
        
        // Then
        #expect(listed.isEmpty)
        #expect(refusal?.message.contains("outside the working directory") == true)
    }
    
    @Test("A directory reached through a link lists what it reads", arguments: ["link/base", "direct"])
    func aLinkedDirectoryListsItsFiles(path: String) async throws {
        // Given
        let root = try makeBase()
        defer { try? FileManager.default.removeItem(at: root) }
        try write("visible", to: "real/base/sub/a.md", in: root)
        try FileManager.default.createSymbolicLink(
            at: root.appendingPathComponent("link"),
            withDestinationURL: root.appendingPathComponent("real")
        )
        try FileManager.default.createSymbolicLink(
            at: root.appendingPathComponent("direct"),
            withDestinationURL: root.appendingPathComponent("real/base")
        )
        let sut = WorkingDirectory(directory: root.appendingPathComponent(path))
        
        // When
        let listed = await sut.all()
        
        // Then
        #expect(listed.map(\.path) == ["sub/a.md"])
        #expect(listed.first?.size == 7)
        #expect(try await sut.readInside("sub/a.md") == "visible")
    }
    
    @Test("A file inside a package directory is listed, as it is read")
    func aFileInsideAPackageIsListed() async throws {
        // Given
        let base = try makeBase()
        defer { try? FileManager.default.removeItem(at: base) }
        try write("project", to: "X.xcodeproj/project.pbxproj", in: base)
        let sut = WorkingDirectory(directory: base)
        
        // When
        let listed = await sut.all().map(\.path)
        
        // Then
        #expect(listed == ["X.xcodeproj/project.pbxproj"])
        #expect(try await sut.readInside("X.xcodeproj/project.pbxproj") == "project")
    }
    
    // MARK: - Public
    @Test("an address names a file of its package, and never one of the directory")
    func addressOfAnPackage() async throws {
        // Given
        let base = try temporary.make("base")
        let tool = try temporary.make("tool/workflow")
        try "own".write(to: tool.appendingPathComponent("a.yaml"), atomically: true, encoding: .utf8)
        try "shadow".write(to: base.appendingPathComponent("tool:a.yaml"), atomically: true, encoding: .utf8)
        try "shadow".write(to: base.appendingPathComponent("none:a.yaml"), atomically: true, encoding: .utf8)
        let sut = WorkingDirectory(
            directory: base,
            packages: PackageSet(
                packages: [Package(name: "tool", directory: tool.deletingLastPathComponent(), services: [])],
                disabled: ["off"]
            )
        )
        
        // When
        // Then
        #expect(try await sut.read("tool:a.yaml") == "own")
        #expect(try await sut.file(at: "tool:b.yaml") == nil)
        #expect(try await sut.file(at: "none:a.yaml") == nil)
        #expect(sut.absence(of: "none:a.yaml").contains("no package 'none'"))
        #expect(sut.absence(of: "off:a.yaml").contains("'off' is turned off"))
        #expect(await sut.all().isEmpty)
        
        for path in ["tool:../workflow/a.yaml", "tool:/a.yaml", "tool:", "tool:./a.yaml"] {
            await #expect(throws: ResourceError.self, "\(path)") { try await sut.file(at: path) }
        }
        
        await #expect(throws: ResourceError.self) { try await sut.readInside("tool:a.yaml") }
        #expect(try await sut.folder("tool:sub/..") == tool.path + "/sub/..")
        await #expect(throws: ResourceError.self) { try await sut.folder("none:sub") }
    }
    
    // MARK: - Private
    private func makeBase() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("forge-res-\(UUID().uuidString.prefix(6))")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        
        return directory
    }
    
    private func write(_ text: String, to path: String, in base: URL) throws {
        let url = base.appendingPathComponent(path)
        
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try text.write(to: url, atomically: true, encoding: .utf8)
    }
}
