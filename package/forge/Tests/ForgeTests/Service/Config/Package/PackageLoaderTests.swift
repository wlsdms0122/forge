//
//  PackageLoaderTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/30/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("PackageLoader Tests")
struct PackageLoaderTests {
    // MARK: - Property
    private let temporary = TemporaryDirectory("package")
    
    // MARK: - Initializer
    // MARK: - Test
    @Test("every folder in the folder is a package, by the name it says and not its folder's")
    func folders() throws {
        // Given
        try write("format = 1\nname = \"b\"", to: "package/first")
        try write("format = 1\nname = \"a\"", to: "package/second")
        try temporary.make("package/.hidden")
        try temporary.write("", to: "package/file")
        let sut = makeLoader()
        
        // When
        let found = sut.load(enabled: [:])
        
        // Then
        #expect(found.packages.map(\.name) == ["a", "b"])
        #expect(found.packages.map(\.directory.lastPathComponent) == ["second", "first"])
        #expect(found.skipped.isEmpty)
    }
    
    @Test("a link is the folder it leads to")
    func link() throws {
        // Given
        let target = try write("format = 1\nname = \"a\"\n[service.s]\ncommand = ['./run']", to: "elsewhere")
        let folder = try temporary.make("package")
        try FileManager.default.createSymbolicLink(
            at: folder.appendingPathComponent("link"),
            withDestinationURL: target
        )
        let sut = makeLoader()
        
        // When
        let found = sut.load(enabled: [:])
        
        // Then
        #expect(found.packages.first?.directory.path == target.path)
        #expect(found.packages.first?.services.first?.command == [target.path + "/run"])
    }
    
    @Test("a link that leads nowhere is told by its own name")
    func linkToNowhere() throws {
        // Given
        let folder = try temporary.make("package")
        try FileManager.default.createSymbolicLink(
            at: folder.appendingPathComponent("link"),
            withDestinationURL: temporary.url.appendingPathComponent("gone")
        )
        let sut = makeLoader()
        
        // When
        let found = sut.load(enabled: [:])
        
        // Then
        #expect(found.packages.isEmpty)
        #expect(found.skipped.map(\.table) == ["package.link"])
    }
    
    @Test("without the folder there is no package and nothing to say")
    func noFolder() throws {
        // Given
        let sut = makeLoader()
        
        // When
        let found = sut.load(enabled: [:])
        
        // Then
        #expect(found.packages.isEmpty)
        #expect(found.skipped.isEmpty)
    }
    
    @Test("of two with one name neither is there, and both folders are told")
    func oneNameTwice() throws {
        // Given
        try write("format = 1\nname = \"a\"", to: "package/first")
        try write("format = 1\nname = \"a\"", to: "package/second")
        let sut = makeLoader()
        
        // When
        let found = sut.load(enabled: ["a": true])
        
        // Then
        #expect(found.packages.isEmpty)
        #expect(found.skipped.map(\.table) == ["package.a"])
        #expect(found.skipped.first?.reason.contains("/first") == true)
        #expect(found.skipped.first?.reason.contains("/second") == true)
    }
    
    @Test("one that is turned off is left out and not told of, though it does not read or is not there")
    func turnedOff() throws {
        // Given
        try write("format = 1\nname = \"a\"", to: "package/first")
        try write("format =", to: "package/broken")
        let sut = makeLoader()
        
        // When
        let found = sut.load(enabled: ["a": false, "broken": false, "none": false])
        
        // Then
        #expect(found.packages.isEmpty)
        #expect(found.skipped.isEmpty)
        #expect(found.disabled == ["a", "broken", "none"])
    }
    
    @Test("one that is to be there and is not is told once")
    func absentOrBroken() throws {
        // Given
        try write("format =", to: "package/broken")
        try write("format = 1\nname = \"a\"", to: "package/a")
        let sut = makeLoader()
        
        // When
        let found = sut.load(enabled: ["a": true, "broken": true, "none": true])
        
        // Then
        #expect(found.packages.map(\.name) == ["a"])
        #expect(found.skipped.map(\.table) == ["package.broken", "package.none"])
    }
    
    @Test("a declaration without a format or a name it reads is no package", arguments: [
        ("name = \"a\"", "format"),
        ("format = 2\nname = \"a\"", "format 2"),
        ("format = \"1\"\nname = \"a\"", "format"),
        ("format = 1", "name"),
        ("format = 1\nname = \"a:b\"", "a:b"),
        ("format = 1\nname = \"..\"", "name"),
        ("format = 1\nname = \"instance\"", "instance"),
        ("format =", "package.toml")
    ])
    func unreadableDeclaration(text: String, word: String) throws {
        // Given
        try write(text, to: "package/a")
        let sut = makeLoader()
        
        // When
        let found = sut.load(enabled: [:])
        
        // Then
        #expect(found.packages.isEmpty)
        #expect(found.skipped.map(\.table) == ["package.a"])
        #expect(found.skipped.first?.reason.contains(word) == true)
    }
    
    @Test("a table it does not know and a service that does not read are left out by themselves")
    func partsLeftOut() throws {
        // Given
        try write(
            """
            format = 1
            name = "a"
            
            [later]
            key = 1
            
            [service.good]
            command = ["good"]
            
            [service.bare]
            
            [service.wrong]
            command = ["wrong"]
            unknown = true
            
            [service."no name"]
            command = ["wrong"]
            
            [service]
            text = "no table"
            """,
            to: "package/a"
        )
        let sut = makeLoader()
        
        // When
        let found = sut.load(enabled: [:])
        
        // Then
        #expect(found.packages.first?.services.map(\.name) == ["good"])
        #expect(Set(found.skipped.map(\.table)) == ["package.a"])
        
        for word in ["'later'", "service.bare", "'unknown'", "'text'", "package.toml [service.no name]"] {
            #expect(found.skipped.contains { table in table.reason.contains(word) }, "\(word)")
        }
    }
    
    @Test("each relative path of a service is under the folder of the package")
    func pathsOfAService() throws {
        // Given
        let folder = try write(
            """
            format = 1
            name = "a"
            
            [service.own]
            command = ["bin/run", "x"]
            working_directory = "svc"
            log_file = "log/own.log"
            spawn_on_send = true
            
            [service.path]
            command = ["run"]
            """,
            to: "package/a"
        )
        let sut = makeLoader()
        
        // When
        let services = sut.load(enabled: [:]).packages.flatMap(\.services)
        
        // Then
        #expect(services.map(\.command) == [[folder.path + "/bin/run", "x"], ["run"]])
        #expect(services.first?.workingDirectory?.path == folder.path + "/svc")
        #expect(services.first?.logFile?.path == folder.path + "/log/own.log")
        #expect(services.map(\.spawnOnSend) == [true, false])
        #expect(services.map(\.autoSpawn) == [false, true])
    }
    
    // MARK: - Public
    // MARK: - Private
    private func makeLoader() -> PackageLoader {
        PackageLoader(directory: temporary.url.appendingPathComponent("package"))
    }
    
    @discardableResult
    private func write(_ manifest: String, to folder: String) throws -> URL {
        let directory = try temporary.make(folder)
        try manifest.write(to: directory.appendingPathComponent("package.toml"), atomically: true, encoding: .utf8)
        
        return directory
    }
}
