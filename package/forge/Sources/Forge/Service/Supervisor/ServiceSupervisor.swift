//
//  ServiceSupervisor.swift
//  Forge
//
//  Created by JSilver on 8/8/26.
//

import Foundation

actor ServiceSupervisor {
    private enum State: String {
        case waiting, stopped, running, backoff, failed
    }
    
    private enum Request {
        case run, shutdown
    }
    
    private final class Instance {
        // MARK: - Property
        /// What was last asked of the service, by anyone.
        var lastRequest: Request?
        var desiredRunning = false
        var state: State = .stopped
        var process: ChildProcess?
        var startedAt: Date?
        var consecutiveCrashes = 0
        var lastExitCode: Int32?
        var loop: Task<Void, Never>?
        
        // MARK: - Initializer
        // MARK: - Public
        // MARK: - Private
    }
    
    // MARK: - Property
    private var specs: [String: ServiceConfig]
    private var instances: [String: Instance] = [:]
    private var shuttingDown = false
    private var booted = false
    /// The boot is over, and what the daemon before left is gone.
    private var isUp = false
    
    private let tokenAuthority: TokenAuthority
    private let directory: URL
    
    // MARK: - Initializer
    init(services: [ServiceConfig], directory: URL, tokenAuthority: TokenAuthority) {
        self.specs = Dictionary(
            uniqueKeysWithValues: services.map { service in (service.name, service) }
        )
        self.tokenAuthority = tokenAuthority
        self.directory = directory
        
        for service in services where service.autoSpawn {
            let instance = Instance()
            instance.lastRequest = .run
            instances[service.name] = instance
        }
    }
    
    // MARK: - Public
    func boot() async {
        guard !booted else { return }
        
        booted = true
        
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        
        await reapStaleOrphans()
        
        for name in specs.keys.sorted() where specs[name]?.autoSpawn == true {
            await start(name)
        }
        
        isUp = true
    }
    
    /// Starts no service from here on; those that run stay up.
    func beginShutdown() {
        shuttingDown = true
    }
    
    func stopAll() async {
        beginShutdown()
        
        for instance in instances.values {
            instance.desiredRunning = false
            instance.loop?.cancel()
        }
        
        let running = instances.values.compactMap(\.process)
        
        for process in running where process.isRunning {
            Subprocess.signalTree(pid: process.processIdentifier, signal: SIGTERM)
        }
        
        let deadline = ContinuousClock.now + .seconds(5)
        
        while running.contains(where: \.isRunning), ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(100))
        }
        
        for process in running where process.isRunning {
            Subprocess.signalTree(pid: process.processIdentifier, signal: SIGKILL)
        }
        
        for instance in instances.values { await instance.loop?.value }
    }
    
    func run(_ name: String) async throws -> ServiceStatusRecord {
        guard specs[name] != nil else {
            throw ProtocolError("service.run: '\(name)' is not in config: add [service.\(name)] to the daemon's config file (`forge status` names it), then `forge reload`")
        }
        
        guard !shuttingDown else {
            throw DaemonShuttingDown("service.run: daemon is shutting down")
        }
        
        instance(name).lastRequest = .run
        
        await start(name)
        await waitFirstTransition(name)
        
        return statusRecord(name)
    }
    
    func shutdown(_ name: String) async throws -> ServiceStatusRecord {
        guard specs[name] != nil || instances[name] != nil else {
            throw ProtocolError("service.shutdown: unknown service '\(name)'")
        }
        
        instance(name).lastRequest = .shutdown
        
        await stop(name)
        
        return statusRecord(name)
    }
    
    func restart(_ name: String) async throws -> ServiceStatusRecord {
        guard specs[name] != nil else {
            throw ProtocolError("service.restart: '\(name)' is not in config")
        }
        
        guard !shuttingDown else {
            throw DaemonShuttingDown("service.restart: daemon is shutting down")
        }
        
        instance(name).lastRequest = .run
        
        await stop(name)
        await start(name)
        await waitFirstTransition(name)
        
        return statusRecord(name)
    }
    
    /// Returns where a service of the name is on its way, so what is sent to it
    /// may wait, and starts one that starts by what is sent to it. Throws
    /// `ServiceUnavailable` where none comes.
    func summon(_ name: String) async throws {
        guard let spec = specs[name] else {
            throw ServiceUnavailable("no service '\(name)' is registered")
        }
        
        let instance = instances[name]
        
        if shuttingDown, instance?.process == nil {
            throw ServiceUnavailable("service '\(name)' is not running, and the daemon is shutting down")
        }
        
        let remedy = "`forge service run \(name)` starts it"
        
        switch instance?.lastRequest {
        case .run where instance?.state == .failed:
            throw ServiceUnavailable("service '\(name)' kept ending and is given up: \(remedy)")
        
        case .run:
            return
        
        case .shutdown:
            throw ServiceUnavailable("service '\(name)' was shut down: \(remedy)")
        
        case nil where spec.spawnOnSend && !isUp:
            return
        
        case nil where spec.spawnOnSend:
            self.instance(name).lastRequest = .run
            
            await start(name)
        
        case nil:
            throw ServiceUnavailable("service '\(name)' is not running: \(remedy)")
        }
    }
    
    func statuses() -> [ServiceStatusRecord] {
        specs.keys.sorted().map { name in statusRecord(name) }
    }
    
    func reload(_ newSpecs: [ServiceConfig]) async -> [String: [String]] {
        let newMap = Dictionary(
            uniqueKeysWithValues: newSpecs.map { service in (service.name, service) }
        )
        let added = newMap.keys.filter { name in specs[name] == nil }.sorted()
        let removed = specs.keys.filter { name in newMap[name] == nil }.sorted()
        let changed = newMap.keys
            .filter { name in specs[name] != nil && specs[name] != newMap[name] }
            .sorted()
        
        specs = newMap
        
        // One declared again under the name was asked for nothing yet.
        for name in removed { instances[name]?.lastRequest = nil }
        for name in added where newMap[name]?.autoSpawn == true { instance(name).lastRequest = .run }
        
        // A reload that comes while this one waits may declare a name again, and
        // start it.
        for name in removed where specs[name] == nil {
            await stop(name)
            
            if specs[name] == nil { instances.removeValue(forKey: name) }
        }
        
        for name in added where newMap[name]?.autoSpawn == true {
            await start(name)
        }
        
        return ["added": added, "removed": removed, "changed": changed]
    }
    
    // MARK: - Private
    /// Starts the service where that is still what was last asked of it, once
    /// its old process is over.
    private func start(_ name: String) async {
        let instance = instance(name)
        
        while true {
            if shuttingDown || instance.lastRequest != .run { return }
            if instance.desiredRunning, instance.loop != nil { return }
            
            guard let old = instance.loop else { break }
            
            await old.value
        }
        
        instance.desiredRunning = true
        instance.consecutiveCrashes = 0
        instance.lastExitCode = nil
        instance.state = .stopped
        instance.loop = Task { await self.superviseLoop(name) }
    }
    
    private func waitFirstTransition(_ name: String) async {
        let deadline = ContinuousClock.now + .seconds(2)
        
        while ContinuousClock.now < deadline {
            guard let instance = instances[name] else { return }
            
            if instance.state != .stopped || !instance.desiredRunning { return }
            
            try? await Task.sleep(for: .milliseconds(20))
        }
    }
    
    private func stop(_ name: String) async {
        guard let instance = instances[name] else { return }
        
        let loop = instance.loop
        instance.desiredRunning = false
        loop?.cancel()
        
        if let process = instance.process, process.isRunning {
            Subprocess.signalTree(pid: process.processIdentifier, signal: SIGTERM)
            
            let deadline = ContinuousClock.now + .seconds(5)
            
            while process.isRunning, ContinuousClock.now < deadline {
                try? await Task.sleep(for: .milliseconds(100))
            }
            
            if process.isRunning {
                Subprocess.signalTree(pid: process.processIdentifier, signal: SIGKILL)
            }
        }
        
        await loop?.value
    }
    
    private func superviseLoop(_ name: String) async {
        guard let instance = instances[name] else { return }
        
        var delay = specs[name]?.restart.backoffInitial ?? .seconds(1)
        
        while instance.desiredRunning, let spec = specs[name] {
            let exitBox = ExitBox()
            let process: ChildProcess
            
            do {
                process = try spawn(spec, exitBox: exitBox)
            } catch {
                instance.consecutiveCrashes += 1
                
                await Log.shared.append(
                    "service.spawn_failed",
                    [
                        "service": name,
                        "error": String(describing: error),
                        "crashes": instance.consecutiveCrashes
                    ],
                    level: .default,
                    category: "service"
                )
                
                if instance.consecutiveCrashes >= spec.restart.crashLoopLimit {
                    instance.state = .failed
                    instance.desiredRunning = false
                    
                    break
                }
                
                instance.state = .backoff
                
                try? await Task.sleep(for: delay)
                
                delay = min(delay * 2, spec.restart.backoffMax)
                
                continue
            }
            
            instance.process = process
            instance.startedAt = Date()
            instance.state = .running
            
            writePidFile(name: name, pid: process.processIdentifier)
            
            await Log.shared.append(
                "service.spawn",
                ["service": name, "pid": Int(process.processIdentifier)],
                level: .default,
                category: "service"
            )
            
            let code = await exitBox.wait()
            let uptime = Date().timeIntervalSince(instance.startedAt ?? Date())
            instance.process = nil
            instance.startedAt = nil
            instance.lastExitCode = code
            
            removePidFile(name)
            
            if !instance.desiredRunning {
                instance.state = .stopped
                
                await Log.shared.append(
                    "service.stop",
                    ["service": name, "exit_code": Int(code)],
                    level: .default,
                    category: "service"
                )
                
                break
            }
            
            let stableSeconds = TimeInterval(spec.restart.stableUptime.components.seconds)
            
            if uptime >= stableSeconds {
                instance.consecutiveCrashes = 1
                delay = spec.restart.backoffInitial
            } else {
                instance.consecutiveCrashes += 1
            }
            
            await Log.shared.append(
                "service.crash",
                [
                    "service": name,
                    "exit_code": Int(code),
                    "uptime_s": Int(uptime),
                    "crashes": instance.consecutiveCrashes
                ],
                level: .default,
                category: "service"
            )
            
            if instance.consecutiveCrashes >= spec.restart.crashLoopLimit {
                instance.state = .failed
                instance.desiredRunning = false
                
                await Log.shared.append(
                    "service.crash_loop",
                    ["service": name, "crashes": instance.consecutiveCrashes],
                    level: .default,
                    category: "service"
                )
                
                break
            }
            
            instance.state = .backoff
            
            try? await Task.sleep(for: delay)
            
            delay = min(delay * 2, spec.restart.backoffMax)
        }
        
        if instance.state != .failed { instance.state = .stopped }
        
        instance.loop = nil
    }
    
    private func spawn(_ spec: ServiceConfig, exitBox: ExitBox) throws -> ChildProcess {
        let daemon = ProcessInfo.processInfo.environment
        var environment = daemon.merging(spec.environment) { _, written in written }
        
        // What leads to the daemon is not the table's to say.
        for key in ["FORGE_SOCKET", "FORGE_STATE"] { environment[key] = daemon[key] }
        
        environment["FORGE_ACCESS_TOKEN"] = tokenAuthority.mint(
            TokenClaims(principal: "service:\(spec.name)")
        )
        
        for (key, value) in SubprocessEnv.forgeBinEnv(path: environment["PATH"]) { environment[key] = value }
        
        let log = try openLogFile(spec)
        
        defer { try? log.close() }
        
        let process = try ChildProcess(
            command: spec.command,
            cwd: spec.workingDirectory?.path,
            environment: environment,
            standardInput: nil,
            standardOutput: log.fileDescriptor,
            standardError: log.fileDescriptor
        )
        
        process.onExit { exitCode in exitBox.complete(exitCode) }
        
        return process
    }
    
    private func openLogFile(_ spec: ServiceConfig) throws -> FileHandle {
        let url = spec.logFile ?? directory.appendingPathComponent("\(spec.name).log")
        let fileManager = FileManager.default
        
        try fileManager.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        
        if !fileManager.fileExists(atPath: url.path) {
            fileManager.createFile(atPath: url.path, contents: nil)
        }
        
        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        
        return handle
    }
    
    private func pidFileURL(_ name: String) -> URL {
        directory.appendingPathComponent("\(name).pid")
    }
    
    /// A pid is handed out again once its process is gone, so the record tells
    /// its process by when it started too. One already gone leaves none.
    private func writePidFile(name: String, pid: Int32) {
        guard let startedAt = Subprocess.startTime(of: pid) else { return }
        
        let info: [String: Any] = [
            "service":    name,
            "pid":        Int(pid),
            "started_at": ISO8601.string(startedAt)
        ]
        
        if let data = try? JSONSerialization.data(withJSONObject: info, options: [.sortedKeys]) {
            try? data.write(to: pidFileURL(name))
        }
    }
    
    private func removePidFile(_ name: String) {
        try? FileManager.default.removeItem(at: pidFileURL(name))
    }
    
    private func reapStaleOrphans() async {
        let fileManager = FileManager.default
        
        guard let entries = try? fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil
        )
        else {
            return
        }
        
        var alive: [(URL, Int32)] = []
        
        for url in entries where url.pathExtension == "pid" {
            guard let data = try? Data(contentsOf: url),
                let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                let pid = (object["pid"] as? Int).map(Int32.init)
            else {
                try? fileManager.removeItem(at: url)
                
                continue
            }
            
            guard kill(pid, 0) == 0 else {
                try? fileManager.removeItem(at: url)
                
                continue
            }
            
            guard
                let startedAt = object["started_at"] as? String,
                Subprocess.startTime(of: pid).map(ISO8601.string) == startedAt
            else {
                try? fileManager.removeItem(at: url)
                
                await Log.shared.append(
                    "service.reap_skip",
                    [
                        "pid": Int(pid),
                        "pid_file": url.lastPathComponent,
                        "reason": "pid reused by another process"
                    ],
                    level: .default,
                    category: "service"
                )
                
                continue
            }
            
            Subprocess.signalTree(pid: pid, signal: SIGTERM)
            alive.append((url, pid))
        }
        
        guard !alive.isEmpty else { return }
        
        let deadline = ContinuousClock.now + .seconds(5)
        
        while alive.contains(where: { entry in kill(entry.1, 0) == 0 }),
            ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(100))
        }
        
        for (url, pid) in alive {
            if kill(pid, 0) == 0 { Subprocess.signalTree(pid: pid, signal: SIGKILL) }
            
            if let data = try? Data(contentsOf: url),
                let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                let current = object["pid"] as? Int, Int32(current) != pid {
                continue
            }
            
            try? fileManager.removeItem(at: url)
            
            await Log.shared.append(
                "service.reap",
                ["pid": Int(pid), "pid_file": url.lastPathComponent],
                level: .default,
                category: "service"
            )
        }
    }
    
    private func instance(_ name: String) -> Instance {
        if let existing = instances[name] { return existing }
        
        let created = Instance()
        instances[name] = created
        
        return created
    }
    
    private func statusRecord(_ name: String) -> ServiceStatusRecord {
        let instance = instances[name]
        let isWaiting = specs[name]?.spawnOnSend == true && instance?.lastRequest == nil
        
        return ServiceStatusRecord(
            name: name,
            state: (isWaiting ? .waiting : instance?.state ?? .stopped).rawValue,
            pid: instance?.process?.processIdentifier,
            startedAt: instance?.startedAt,
            consecutiveCrashes: instance?.consecutiveCrashes ?? 0,
            lastExitCode: instance?.lastExitCode,
            autoSpawn: specs[name]?.autoSpawn ?? false
        )
    }
}
