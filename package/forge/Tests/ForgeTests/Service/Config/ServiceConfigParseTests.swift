//
//  ServiceConfigParseTests.swift
//  ForgeTests
//
//  Created by JSilver on 8/8/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("ServiceConfigParse Tests")
struct ServiceConfigParseTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("[service.*] blocks are read as service definitions")
    func parseServiceBlocks() throws {
        // Given
        let temporaryDirectory = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("forge-svc-toml-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: temporaryDirectory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temporaryDirectory) }
        let toml = temporaryDirectory.appendingPathComponent("config.toml")
        try """
        [service.slack]
        command    = ["python3", "-m", "slack"]
        working_directory = "./svc"
        log_file   = "./log/slack.log"
        auto_spawn = false
        environment.PYTHONPATH = "../runtime"

        [service.bare]
        command = ["sleep", "60"]

        [service.tabled.environment]
        A = "1"

        [service.tabled]
        command = ["sleep", "60"]
        """.write(to: toml, atomically: true, encoding: .utf8)
        let directory = URL(fileURLWithPath: temporaryDirectory.path, isDirectory: true)
        let config = try ConfigLoader.build(file: try ConfigLoader.parse(toml), tomlDirectory: directory, instanceHome: temporaryDirectory, environment: [:])
        
        // When
        
        // Then
        #expect(config.services.count == 3)
        let slack = try #require(config.services.first { service in service.name == "slack" })
        #expect(slack.command == ["python3", "-m", "slack"])
        #expect(slack.workingDirectory?.path == temporaryDirectory.appendingPathComponent("svc").path)
        #expect(slack.logFile?.path == temporaryDirectory.appendingPathComponent("log/slack.log").path)
        #expect(!slack.autoSpawn)
        #expect(slack.environment == ["PYTHONPATH": "../runtime"])
        let bare = try #require(config.services.first { service in service.name == "bare" })
        #expect(bare.autoSpawn, "auto_spawn defaults to true")
        #expect(bare.workingDirectory == nil)
        let tabled = try #require(config.services.first { service in service.name == "tabled" })
        #expect(tabled.environment == ["A": "1"])
    }
    
    @Test(
        "One that starts by what is sent to it does not start with the daemon, unless it is written to",
        arguments: [
            ("spawn_on_send = true", false, true),
            ("spawn_on_send = true\nauto_spawn = true", true, true),
            ("spawn_on_send = false", true, false),
            ("auto_spawn = false", false, false)
        ]
    )
    func spawnOnSendMovesTheDefaultOfAutoSpawn(written: String, autoSpawn: Bool, spawnOnSend: Bool) throws {
        // Given
        let temporaryDirectory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("forge-svc-toml-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: temporaryDirectory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temporaryDirectory) }
        let toml = temporaryDirectory.appendingPathComponent("config.toml")
        try "[service.svc]\ncommand = [\"sleep\", \"60\"]\n\(written)\n"
            .write(to: toml, atomically: true, encoding: .utf8)

        // When
        let config = try ConfigLoader.build(
            file: try ConfigLoader.parse(toml),
            tomlDirectory: temporaryDirectory,
            instanceHome: temporaryDirectory,
            environment: [:]
        )

        // Then
        let service = try #require(config.services.first)
        #expect(service.autoSpawn == autoSpawn)
        #expect(service.spawnOnSend == spawnOnSend)
    }

    @Test("A relative command path resolves against the directory containing the toml")
    func relativeCommandPathResolvesAgainstTheTOML() throws {
        // Given
        let temporaryDirectory = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("forge-svc-toml-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: temporaryDirectory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temporaryDirectory) }
        let toml = temporaryDirectory.appendingPathComponent("config.toml")
        try """
        [service.venv]
        command = ["../venv/bin/python", "-m", "svc"]
        """.write(to: toml, atomically: true, encoding: .utf8)
        let directory = URL(fileURLWithPath: temporaryDirectory.path, isDirectory: true)
        let config = try ConfigLoader.build(file: try ConfigLoader.parse(toml), tomlDirectory: directory, instanceHome: temporaryDirectory, environment: [:])
        
        // When
        
        // Then
        let service = try #require(config.services.first)
        #expect(service.command[0] == temporaryDirectory.deletingLastPathComponent().appendingPathComponent("venv/bin/python").path, "path-like relative command must anchor to the toml dir, not the service cwd")
        #expect(Array(service.command.dropFirst()) == ["-m", "svc"])
    }
    
    @Test("A service without a command is skipped")
    func serviceWithoutCommandIsSkipped() throws {
        // Given
        let temporaryDirectory = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("forge-svc-toml-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: temporaryDirectory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temporaryDirectory) }
        let toml = temporaryDirectory.appendingPathComponent("config.toml")
        try """
        [service.broken]
        working_directory = "./svc"
        """.write(to: toml, atomically: true, encoding: .utf8)
        
        // When
        let config = try ConfigLoader.loadResolved(configPath: toml.path, instanceHome: temporaryDirectory).config
        
        // Then
        #expect(config.services.isEmpty)
    }
    
    // MARK: - Public
    @Test("the file's service stands before a package's, and of two packages neither has the name")
    func seatOfAService() throws {
        // Given
        let temporary = TemporaryDirectory("seat")
        let home = try temporary.make("home")
        
        for name in ["a", "b"] {
            try temporary.make("package/\(name)")
            try temporary.write(
                """
                format = 1
                name = "\(name)"
                [service.own]
                command = ["\(name)"]
                [service.shared]
                command = ["\(name)"]
                [service.of-\(name)]
                command = ["\(name)"]
                """,
                to: "package/\(name)/package.toml"
            )
        }
        
        try temporary.write("[service.own]\ncommand = ['mine']\n[service.of-a]", to: "home/config.toml")
        
        // When
        let (config, report) = try ConfigLoader.loadResolved(
            instanceHome: home,
            environment: [:],
            shippedPackages: temporary.url.appendingPathComponent("package")
        )
        let later = try ConfigLoader.loadResolved(
            instanceHome: home,
            environment: [:],
            shippedPackages: temporary.url.appendingPathComponent("none"),
            inForce: config.packages
        ).config
        
        // Then
        let sources = Dictionary(uniqueKeysWithValues: report.entries.map { entry in (entry.key, entry.source.label) })
        
        #expect(Dictionary(uniqueKeysWithValues: config.services.map { service in (service.name, service.command) })
            == ["own": ["mine"], "of-a": ["a"], "of-b": ["b"]])
        #expect(sources["service.own"] == "toml")
        #expect(sources["service.of-b"] == "package (b)")
        #expect(sources["package.a"] == "default")
        #expect(config.skipped.map(\.table) == ["package.a", "package.b", "service.of-a"])
        #expect(later.services == config.services)
        #expect(later.skipped == config.skipped)
        #expect(later.packages.packages.isEmpty)
    }
    
    @Test("a folder of packages that is written has to be there, and the one that ships does not")
    func folderOfPackages() throws {
        // Given
        let temporary = TemporaryDirectory("package-folder")
        let home = try temporary.make("home")
        let none = temporary.url.appendingPathComponent("none")
        
        // When
        let shipped = try ConfigLoader.loadResolved(instanceHome: home, environment: [:], shippedPackages: none)
        let named = try ConfigLoader.loadResolved(
            instanceHome: home,
            environment: ["FORGE_PACKAGE_DIRECTORY": none.path],
            shippedPackages: none
        )
        
        // Then
        #expect(shipped.config.skipped.isEmpty)
        #expect(named.config.skipped.map(\.table) == ["directory.package"])
        #expect(named.report.entries.first { entry in entry.key == "directory.package" }?.source.label
            == "environment (FORGE_PACKAGE_DIRECTORY)")
    }
    
    @Test("the packages that ship are in lib/forge/package beside the folder of the binary")
    func folderThatShips() {
        // Given
        let binary = SubprocessEnv.executable.deletingLastPathComponent()
        
        // When
        // Then
        #expect(ConfigLoader.shippedPackages.path == binary.deletingLastPathComponent().path + "/lib/forge/package")
    }
    
    // MARK: - Private
}
