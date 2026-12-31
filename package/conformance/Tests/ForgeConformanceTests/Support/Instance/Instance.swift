//
//  Instance.swift
//  ForgeConformanceTests
//
//  Created by JSilver on 12/27/26.
//

import Foundation

/// A daemon of a home of its own, reached as any client reaches one: over its
/// socket and by the command line.
final class Instance {
    // MARK: - Property
    private static let name = "x"
    private static let binaries = ProcessInfo.processInfo.environment["FORGE_CONFORMANCE_BINARIES"]
        .map { path in URL(filePath: path) }
        ?? Bundle(for: Instance.self).bundleURL.deletingLastPathComponent()
    
    /// The words a case may write in angle brackets for what only a run of it
    /// knows.
    let words: [String: Value]
    
    private(set) var token = ""
    private(set) var daemon: Process?
    
    private let root: URL
    private let home: URL
    private let environment: [String: String]
    /// The seconds a daemon has to begin in.
    private let patience: TimeInterval
    
    private var bootstrap: URL { root.appending(path: "token") }
    
    // MARK: - Initializer
    init(_ setting: Setting, patience: TimeInterval = 20) throws {
        // The path of a socket holds 103 characters, so the root is a short one.
        var template = Array("/tmp/forge-XXXXXX".utf8CString)
        
        guard mkdtemp(&template) != nil else { throw ConformanceError("no folder for an instance") }
        
        let root = URL(filePath: "/private" + String(cString: template))
        let binaries = Self.binaries
        let home = root.appending(path: "forge/\(Self.name)")
        let agent = Series.specification.appending(path: "../test/agent-stub").standardizedFileURL
        let words = [
            "home": home.path(),
            "agent": agent.path(),
            "forge": binaries.appending(path: "forge").path(),
            "inbox": binaries.appending(path: "forge-inbox").path(),
            "mailbox": binaries.appending(path: "forge-mailbox").path(),
            "job": binaries.appending(path: "forge-job").path()
        ].mapValues { path in Value.text(path) }
        
        self.root = root
        self.home = home
        self.words = words
        self.patience = patience
        // Neither the agents of the machine nor its instances are reached.
        self.environment = [
            "HOME": root.path(),
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
            "TMPDIR": root.path(),
            "XDG_CONFIG_HOME": root.path(),
            "FORGE_INSTANCE": Self.name
        ]
        .merging(setting.isShipped ? ["FORGE_PACKAGE_DIRECTORY": home.appending(path: "package").path()] : [:]) { $1 }
        .merging(setting.environment.mapValues { value in value.filled(with: words) }) { _, written in written }
        
        if setting.isShipped {
            try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
            
            for (shipped, folder) in [
                ("package", "package"),
                ("workflow", "document"),
                ("policy", "policy"),
                ("package/ember/template", "")
            ] {
                try copy(shipped, into: home.appending(path: folder))
            }
            
            try linkPrograms(from: binaries)
        }
        
        try write(["policy/.keep": "", "document/.keep": "", "config.toml": setting.configuration])
        
        try write(setting.files)
        try write(setting.executables)
        
        for path in setting.executables.keys {
            try FileManager.default.setAttributes(
                [.posixPermissions: 0o755],
                ofItemAtPath: home.appending(path: path).path()
            )
        }
        
        guard !setting.isStopped else { return }
        
        do {
            try boot()
        } catch {
            tearDown()
            
            throw error
        }
    }
    
    // MARK: - Public
    func write(_ files: [String: String]) throws {
        for (path, text) in files {
            let file = home.appending(path: path)
            
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try Data(text.filled(with: words).utf8).write(to: file)
        }
    }
    
    /// The text of a file, or null where there is none.
    func read(_ path: String) -> Value? {
        (try? String(contentsOf: home.appending(path: path), encoding: .utf8)).map(Value.text)
    }
    
    func connect() throws -> Connection {
        try Connection(to: home.appending(path: "forged.sock").path())
    }
    
    func command(_ arguments: [String], token: String?) -> Process {
        let process = Process()
        
        process.executableURL = Self.binaries.appending(path: "forge")
        process.arguments = arguments
        process.environment = environment.merging(token.map { token in ["FORGE_ACCESS_TOKEN": token] } ?? [:]) { $1 }
        process.currentDirectoryURL = home
        
        return process
    }
    
    func restart(killed: Bool) throws {
        stop(killed: killed)
        try boot()
    }
    
    func tearDown() {
        stop(killed: false)
        
        // The folder a daemon gives an agy process lets nothing in it be removed.
        let unlock = Process()
        unlock.executableURL = URL(filePath: "/bin/chmod")
        unlock.arguments = ["-R", "u+w", root.path()]
        
        if (try? unlock.run()) != nil { unlock.waitUntilExit() }
        
        try? FileManager.default.removeItem(at: root)
    }
    
    // MARK: - Private
    /// Copies what is in a folder of `resource/`, beside what is there already.
    private func copy(_ shipped: String, into folder: URL) throws {
        let process = Process()
        
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        process.executableURL = URL(filePath: "/bin/cp")
        process.arguments = [
            "-R",
            Series.specification.appending(path: "../resource/\(shipped)/.").path(),
            folder.path()
        ]
        try process.run()
        process.waitUntilExit()
        
        guard process.terminationStatus == 0 else { throw ConformanceError("\(shipped) was not copied") }
    }
    
    /// The package of a service holds its program, `bin/forge-<name>`, which the
    /// repository has only once it is built.
    private func linkPrograms(from binaries: URL) throws {
        for name in ["inbox", "mailbox", "job"] {
            let folder = home.appending(path: "package/\(name)/bin")
            
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try FileManager.default.createSymbolicLink(
                at: folder.appending(path: "forge-\(name)"),
                withDestinationURL: binaries.appending(path: "forge-\(name)")
            )
        }
    }
    
    private func boot() throws {
        let process = command([], token: nil)
        let log = root.appending(path: "daemon.log")
        
        try? FileManager.default.removeItem(at: bootstrap)
        FileManager.default.createFile(atPath: log.path(), contents: nil)
        
        // A process here hands on no descriptor but the three, so a shell opens
        // the one the daemon writes a token to.
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = [
            "-c",
            "FORGE_BOOTSTRAP_FD=3 exec \"$0\" serve 3> \"$1\"",
            Self.binaries.appending(path: "forge").path(),
            bootstrap.path()
        ]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = try FileHandle(forWritingTo: log)
        try process.run()
        daemon = process
        
        let deadline = Date(timeIntervalSinceNow: patience)
        
        while Date() < deadline, process.isRunning {
            let written = (try? String(contentsOf: bootstrap, encoding: .utf8)) ?? ""
            
            if !written.isEmpty, let connection = try? connect() {
                connection.close()
                token = written.trimmingCharacters(in: .whitespacesAndNewlines)
                
                return
            }
            
            usleep(5_000)
        }
        
        stop(killed: false)
        
        let said = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
        
        throw ConformanceError("the daemon did not begin: \(said.suffix(600))")
    }
    
    private func stop(killed: Bool) {
        guard let daemon else { return }
        
        if killed { kill(daemon.processIdentifier, SIGKILL) } else { daemon.terminate() }
        
        daemon.waitUntilExit()
        self.daemon = nil
    }
}
