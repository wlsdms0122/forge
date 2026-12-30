//
//  ServiceSupervisorTests.swift
//  ForgeTests
//
//  Created by JSilver on 8/8/26.
//

import Foundation
import Testing
@testable import Forge

@Suite("ServiceSupervisor Tests")
final class ServiceSupervisorTests {
    // MARK: - Property
    private let temporaryDirectory: URL
    
    // MARK: - Initializer
    init() throws {
        temporaryDirectory = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("forge-supervisor-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: temporaryDirectory, withIntermediateDirectories: true)
    }
    
    deinit {
        try? FileManager.default.removeItem(at: temporaryDirectory)
    }
    
    // MARK: - Test
    // MARK: - run / shutdown
    @Test("run spawns and shutdown stops")
    func runSpawnsAndShutdownStops() async throws {
        // Given
        let supervisor = makeSupervisor([longRunning("svc", autoSpawn: false)])

        // When
        let started = try await supervisor.run("svc")

        // Then
        #expect(started.state == "running")
        let pid = try #require(started.pid)
        #expect(kill(pid, 0) == 0, "spawned process should be alive")
        let pidFile = temporaryDirectory.appendingPathComponent("svc.pid")
        #expect(FileManager.default.fileExists(atPath: pidFile.path))
        let stopped = try await supervisor.shutdown("svc")
        #expect(stopped.state == "stopped")
        #expect(kill(pid, 0) != 0, "process should be dead after shutdown")
        #expect(!FileManager.default.fileExists(atPath: pidFile.path), "pid file must be removed on clean stop")
    }
    
    @Test("Calling run again while already up still yields one process")
    func runIsIdempotent() async throws {
        // Given
        let supervisor = makeSupervisor([longRunning("svc", autoSpawn: false)])

        // When
        let first = try await supervisor.run("svc")
        let second = try await supervisor.run("svc")

        // Then
        #expect(first.pid == second.pid, "second run must not respawn")
        _ = try await supervisor.shutdown("svc")
    }
    
    @Test("A run during shutdown does not create a double spawn")
    func runDuringShutdownDoesNotDoubleSpawn() async throws {
        // Given
        let supervisor = makeSupervisor([longRunning("svc", autoSpawn: false)])

        // When
        let first = try await supervisor.run("svc")

        // Then
        let oldPid = try #require(first.pid)
        async let stopping = supervisor.shutdown("svc")
        try await Task.sleep(for: .milliseconds(30))
        let second = try await supervisor.run("svc")
        _ = try await stopping
        #expect(second.state == "running")
        let newPid = try #require(second.pid)
        #expect(newPid != oldPid, "old process must be gone, new one spawned")
        #expect(kill(oldPid, 0) != 0, "old process must be dead")
        #expect(kill(newPid, 0) == 0, "exactly one live process")
        _ = try await supervisor.shutdown("svc")
        #expect(kill(newPid, 0) != 0)
    }
    
    @Test("An unknown service throws")
    func runUnknownServiceThrows() async throws {
        // Given
        let supervisor = makeSupervisor([])
        do {

            // When
            _ = try await supervisor.run("ghost")

            // Then
            Issue.record("expected ProtocolError")
        } catch is ProtocolError {
        }
    }
    
    @Test("The PATH a service declares stays, behind the folder of the forge binary")
    func declaredPathStaysBehindTheBinary() async throws {
        // Given
        let written = temporaryDirectory.appendingPathComponent("path")
        let supervisor = makeSupervisor([
            ServiceConfig(
                name: "svc",
                command: ["/bin/sh", "-c", "printf '%s\\n' \"$PATH\" > '\(written.path)'; sleep 60"],
                environment: ["PATH": "/declared:/usr/bin:/bin"],
                autoSpawn: false
            )
        ])

        // When
        _ = try await supervisor.run("svc")
        let path = try await waitForLine(in: written)
        _ = try await supervisor.shutdown("svc")

        // Then
        let binary = SubprocessEnv.executable.deletingLastPathComponent().path
        #expect(path == "\(binary):/declared:/usr/bin:/bin")
    }

    // MARK: - ending
    @Test("One that ends soon after its start has failed, and is not started again", arguments: [0, 7])
    func earlyEndIsAFailure(code: Int32) async throws {
        // Given
        let starts = temporaryDirectory.appendingPathComponent("starts")
        let supervisor = makeSupervisor([script("svc", "echo start >> '\(starts.path)'; echo why; exit \(code)")])
        
        // When
        await supervisor.boot()
        try await waitForState(supervisor, "svc", "failed")
        try await Task.sleep(for: .milliseconds(200))
        
        // Then
        let record = try #require(await supervisor.statuses().first)
        #expect(record.state == "failed")
        #expect(record.lastExitCode == code)
        #expect(record.isSettled)
        #expect(record.reason?.hasPrefix("ended with exit code \(code) after ") == true)
        #expect(record.logFile?.lastPathComponent == "svc.log")
        #expect(try String(contentsOf: starts, encoding: .utf8) == "start\n")
    }
    
    @Test("One that wrote nothing since its start names no log, whatever that holds from before")
    func silentFailureNamesNoLog() async throws {
        // Given
        try "from before\n".write(to: temporaryDirectory.appendingPathComponent("svc.log"), atomically: true, encoding: .utf8)
        let supervisor = makeSupervisor([script("svc", "exit 7")])
        
        // When
        await supervisor.boot()
        try await waitForState(supervisor, "svc", "failed")
        
        // Then
        let record = try #require(await supervisor.statuses().first)
        #expect(record.reason != nil)
        #expect(record.logFile == nil)
    }
    
    @Test("A program that is not there has failed, and what is sent to it hears why")
    func missingProgramIsAFailure() async throws {
        // Given
        let supervisor = makeSupervisor([ServiceConfig(name: "svc", command: ["/nowhere/program"])])
        
        // When
        await supervisor.boot()
        try await waitForState(supervisor, "svc", "failed")
        
        // Then
        let record = try #require(await supervisor.statuses().first)
        #expect(record.reason?.hasPrefix("could not be started: ") == true)
        #expect(record.lastExitCode == nil)
        let error = await #expect(throws: ServiceUnavailable.self) { try await supervisor.summon("svc") }
        #expect(error?.message.contains("could not be started") == true)
    }
    
    @Test("One that ran for long enough is started again at once")
    func lateEndStartsAgain() async throws {
        // Given
        let supervisor = makeSupervisor([script("svc", "exec sleep 60")], stableUptime: .zero)
        let first = try #require(try await supervisor.run("svc").pid)
        
        // When
        kill(first, SIGKILL)
        
        // Then
        let deadline = ContinuousClock.now + .seconds(5)
        var next: Int32?
        
        while next == nil || next == first, ContinuousClock.now < deadline {
            next = await supervisor.statuses().first?.pid
            try await Task.sleep(for: .milliseconds(20))
        }
        
        #expect(next != nil && next != first)
        #expect(await supervisor.statuses().first?.reason == nil)
        await supervisor.stopAll()
    }
    
    @Test(
        "One that starts by what is sent to it goes back to waiting, unless it failed to serve",
        arguments: [
            (registers: true, code: 0, isLong: false, state: "waiting"),
            (registers: true, code: 7, isLong: false, state: "failed"),
            (registers: true, code: 7, isLong: true, state: "waiting"),
            (registers: false, code: 0, isLong: false, state: "failed"),
            (registers: false, code: 0, isLong: true, state: "failed")
        ]
    )
    func endOfOneThatIsSentTo(registers: Bool, code: Int32, isLong: Bool, state: String) async throws {
        // Given
        let go = temporaryDirectory.appendingPathComponent("go")
        let bus = ServiceBus()
        let supervisor = makeSupervisor(
            [script("svc", "while [ ! -e '\(go.path)' ]; do sleep 0.02; done; exit \(code)", spawnOnSend: true)],
            bus: bus,
            stableUptime: isLong ? .zero : .seconds(60)
        )
        await supervisor.boot()
        try await supervisor.summon("svc")
        try await waitForState(supervisor, "svc", "running")
        
        if registers { _ = await bus.register(service: "svc", schema: nil, sink: StubService()) }
        
        // When
        try Data().write(to: go)
        try await waitForState(supervisor, "svc", state)
        
        // Then
        let record = try #require(await supervisor.statuses().first)
        #expect(record.lastExitCode == code)
        #expect(record.isSettled)
        #expect((record.reason == nil) == (state == "waiting"))
        
        if state == "waiting" {
            try FileManager.default.removeItem(at: go)
            try await supervisor.summon("svc")
            try await waitForState(supervisor, "svc", "running")
        } else {
            await #expect(throws: ServiceUnavailable.self) { try await supervisor.summon("svc") }
        }
        
        await supervisor.stopAll()
    }
    
    @Test("One that takes what is sent is on its way until it registers, and missing once that takes too long")
    func registrationIsPartOfTheStart() async throws {
        // Given
        let bus = ServiceBus()
        let supervisor = makeSupervisor(
            [script("svc", "exec sleep 60", autoSpawn: true, spawnOnSend: true)],
            bus: bus,
            registrationLimit: .seconds(1)
        )
        
        // When
        await supervisor.boot()
        try await waitForState(supervisor, "svc", "running")
        let started = try #require(await supervisor.statuses().first)
        try await Task.sleep(for: .milliseconds(1_200))
        let late = try #require(await supervisor.statuses().first)
        _ = await bus.register(service: "svc", schema: nil, sink: StubService())
        let registered = try #require(await supervisor.statuses().first)
        
        // Then
        #expect(!started.isSettled && started.reason == nil)
        #expect(late.isSettled && late.reason?.hasPrefix("runs and has not been registered for ") == true)
        #expect(registered.isSettled && registered.reason == nil)
        await supervisor.stopAll()
    }
    
    @Test("A service that failed is missed no longer once it is shut down")
    func shutdownSettlesAFailure() async throws {
        // Given
        let supervisor = makeSupervisor([script("svc", "exit 7")])
        await supervisor.boot()
        try await waitForState(supervisor, "svc", "failed")
        
        // When
        let record = try await supervisor.shutdown("svc")
        
        // Then
        #expect(record.state == "stopped")
        #expect(record.reason == nil)
    }

    // MARK: - boot (auto_spawn + orphan reaping)
    @Test("Boot spawns only auto_spawn services")
    func bootSpawnsAutoSpawnOnly() async throws {
        // Given
        let supervisor = makeSupervisor([
                longRunning("auto", autoSpawn: true),
                longRunning("manual", autoSpawn: false),
        ])

        // When
        await supervisor.boot()
        try await waitForState(supervisor, "auto", "running")
        let records = await supervisor.statuses()

        // Then
        let manual = try #require(records.first { record in record.name == "manual" })
        #expect(manual.state == "stopped")
        await supervisor.stopAll()
    }
    
    @Test("The boot scan reaps leftover orphan processes")
    func bootReapsStaleOrphan() async throws {
        // Given
        // The record a daemon leaves as it dies, met by the one after it.
        let left = makeSupervisor([longRunning("ghost", autoSpawn: false)])
        let orphan = try #require(try await left.run("ghost").pid)
        let directory = temporaryDirectory.appendingPathComponent("next")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let pidFile = directory.appendingPathComponent("ghost.pid")
        try FileManager.default.copyItem(at: temporaryDirectory.appendingPathComponent("ghost.pid"), to: pidFile)
        let supervisor = ServiceSupervisor(services: [], directory: directory, tokenAuthority: TokenAuthority(), lastRegistered: { _ in nil })

        // When
        await supervisor.boot()

        // Then
        #expect(!FileManager.default.fileExists(atPath: pidFile.path), "stale pid file must be removed")
        #expect(kill(orphan, 0) != 0, "orphan must be reaped on boot")
        await left.stopAll()
    }

    @Test("If the pid was reused, someone else's process is not touched")
    func bootSkipsPidReusedByAnotherProcess() async throws {
        // Given
        let bystander = Process()
        bystander.executableURL = URL(fileURLWithPath: "/bin/sh")
        bystander.arguments = ["-c", "sleep 60"]
        try bystander.run()
        defer { bystander.terminate() }
        let pidFile = temporaryDirectory.appendingPathComponent("ghost.pid")
        let info: [String: Any] = [
            "service": "ghost",
            "pid": Int(bystander.processIdentifier),
            "started_at": "2026-01-01T00:00:00Z",
        ]
        try JSONSerialization.data(withJSONObject: info).write(to: pidFile)
        let supervisor = makeSupervisor([])

        // When
        await supervisor.boot()

        // Then
        #expect(bystander.isRunning, "a process started later than the service must NOT be killed")
        #expect(!FileManager.default.fileExists(atPath: pidFile.path), "stale record must still be removed")
    }

    // MARK: - summon
    @Test("One that starts by what is sent to it is not started before the boot is over")
    func summonBeforeTheBootStartsNothing() async throws {
        // Given
        let supervisor = makeSupervisor([sentTo("svc")])

        // When
        try await supervisor.summon("svc")

        // Then
        #expect(await supervisor.statuses().map(\.state) == ["waiting"])
        await supervisor.boot()
        #expect(await supervisor.statuses().map(\.state) == ["waiting"])
        try await supervisor.summon("svc")
        try await waitForState(supervisor, "svc", "running")
        await supervisor.stopAll()
    }

    @Test("A service that is restarted is on its way all along")
    func summonHoldsThroughARestart() async throws {
        // Given
        let ready = temporaryDirectory.appendingPathComponent("ready")
        let supervisor = makeSupervisor([slowToEnd("svc", ready: ready)])
        await supervisor.boot()
        _ = try await waitForLine(in: ready)
        let before = try #require(await supervisor.statuses().first?.pid)

        // When
        async let restarted = supervisor.restart("svc")
        try await Task.sleep(for: .milliseconds(100))

        // Then
        #expect(await supervisor.statuses().first?.pid == before, "the old process must still be ending")
        try await supervisor.summon("svc")
        #expect(try await restarted.pid != before)
        await supervisor.stopAll()
    }

    @Test("A shutdown that comes while a run waits for the old process has the last word")
    func shutdownOverrulesARunThatWaits() async throws {
        // Given
        let ready = temporaryDirectory.appendingPathComponent("ready")
        let supervisor = makeSupervisor([slowToEnd("svc", ready: ready)])
        await supervisor.boot()
        _ = try await waitForLine(in: ready)

        // When
        async let first = supervisor.shutdown("svc")
        try await Task.sleep(for: .milliseconds(100))
        async let run = supervisor.run("svc")
        try await Task.sleep(for: .milliseconds(100))
        let last = try await supervisor.shutdown("svc")
        _ = try await (first, run)

        // Then
        #expect(last.state == "stopped")
        #expect(await supervisor.statuses().map(\.state) == ["stopped"])
        await #expect(throws: ServiceUnavailable.self) { try await supervisor.summon("svc") }
    }

    @Test("A shutdown that comes while a restart waits for the old process has the last word")
    func shutdownOverrulesARestartThatWaits() async throws {
        // Given
        let ready = temporaryDirectory.appendingPathComponent("ready")
        let supervisor = makeSupervisor([slowToEnd("svc", ready: ready)])
        await supervisor.boot()
        _ = try await waitForLine(in: ready)

        // When
        async let restarted = supervisor.restart("svc")
        try await Task.sleep(for: .milliseconds(100))
        _ = try await supervisor.shutdown("svc")
        _ = try await restarted

        // Then
        #expect(await supervisor.statuses().map(\.state) == ["stopped"])
        await #expect(throws: ServiceUnavailable.self) { try await supervisor.summon("svc") }
    }

    @Test("A shutdown that comes before the boot is over has the last word")
    func shutdownOverrulesTheBoot() async throws {
        // Given
        let supervisor = makeSupervisor([longRunning("svc")])
        try await supervisor.summon("svc")
        _ = try await supervisor.shutdown("svc")

        // When
        await supervisor.boot()

        // Then
        #expect(await supervisor.statuses().map(\.state) == ["stopped"])
        await #expect(throws: ServiceUnavailable.self) { try await supervisor.summon("svc") }
    }

    @Test("What was to start with the daemon starts, though a reload that comes before turns that off")
    func bootStartsWhatItWasToStart() async throws {
        // Given
        let supervisor = makeSupervisor([longRunning("svc")])
        _ = await supervisor.reload([longRunning("svc", autoSpawn: false)])
        
        // When
        await supervisor.boot()
        try await waitForState(supervisor, "svc", "running")
        
        // Then
        #expect(await supervisor.statuses().map(\.isSettled) == [true])
        await supervisor.stopAll()
    }
    
    @Test("A service that is not running is not waited for as the daemon ends")
    func summonFailsAsTheDaemonEnds() async throws {
        // Given
        let supervisor = makeSupervisor([sentTo("svc")])
        await supervisor.boot()

        // When
        await supervisor.beginShutdown()

        // Then
        await #expect(throws: ServiceUnavailable.self) { try await supervisor.summon("svc") }
        #expect(await supervisor.statuses().map(\.state) == ["waiting"])
    }

    // MARK: - reload
    @Test("One declared again as its reload stops it starts by what is sent to it")
    func overlappingReloadLeavesTheServiceWaiting() async throws {
        // Given
        let ready = temporaryDirectory.appendingPathComponent("ready")
        let service = slowToEnd("svc", ready: ready, autoSpawn: false, spawnOnSend: true)
        let supervisor = makeSupervisor([service])
        await supervisor.boot()
        try await supervisor.summon("svc")
        _ = try await waitForLine(in: ready)

        // When
        async let dropped = supervisor.reload([])
        try await Task.sleep(for: .milliseconds(100))
        _ = await supervisor.reload([service])
        _ = await dropped

        // Then
        #expect(await supervisor.statuses().map(\.state) == ["waiting"])
        try await supervisor.summon("svc")
        try await waitForState(supervisor, "svc", "running")
        await supervisor.stopAll()
    }

    @Test("A service a later reload declares again runs under control, though the reload that dropped it is not over")
    func overlappingReloadKeepsTheServiceDeclaredAgain() async throws {
        // Given
        let ready = temporaryDirectory.appendingPathComponent("ready")
        let service = slowToEnd("svc", ready: ready)
        let supervisor = makeSupervisor([service])
        await supervisor.boot()
        _ = try await waitForLine(in: ready)

        // When
        async let dropped = supervisor.reload([])
        try await Task.sleep(for: .milliseconds(100))
        _ = await supervisor.reload([service])
        _ = await dropped

        // Then
        try await waitForState(supervisor, "svc", "running")
        let pid = try #require(await supervisor.statuses().first?.pid)
        _ = try await supervisor.shutdown("svc")
        #expect(kill(pid, 0) != 0, "the service that came back must stop when told to")
    }

    @Test("A shutdown that comes while a reload stops another has the last word over what it adds")
    func shutdownOverrulesAReloadThatWaits() async throws {
        // Given
        let ready = temporaryDirectory.appendingPathComponent("ready")
        let added = longRunning("new")
        let supervisor = makeSupervisor([slowToEnd("old", ready: ready)])
        await supervisor.boot()
        _ = try await waitForLine(in: ready)

        // When
        async let reloaded = supervisor.reload([added])
        try await Task.sleep(for: .milliseconds(100))
        _ = try await supervisor.shutdown("new")
        _ = await reloaded

        // Then
        #expect(await supervisor.statuses().map(\.state) == ["stopped"])
    }

    @Test("Reload stops removed services and starts added ones")
    func reloadStopsRemovedAndStartsAdded() async throws {
        // Given
        let supervisor = makeSupervisor([longRunning("old")])

        // When
        await supervisor.boot()
        try await waitForState(supervisor, "old", "running")
        let oldRecords = await supervisor.statuses()

        // Then
        let oldPid = try #require(oldRecords.first { oldRecord in oldRecord.name == "old" }?.pid)
        let diff = await supervisor.reload([longRunning("new")])
        #expect(diff["removed"] == ["old"])
        #expect(diff["added"] == ["new"])
        #expect(kill(oldPid, 0) != 0, "removed service must be stopped")
        try await waitForState(supervisor, "new", "running")
        let names = await supervisor.statuses().map(\.name)
        #expect(names == ["new"], "removed service must leave the table")
        await supervisor.stopAll()
    }
    
    // MARK: - teardown reaches the whole process tree
    @Test("Shutdown reaps even the service's grandchildren")
    func shutdownReapsServiceGrandchild() async throws {
        // Given
        let pidFile = temporaryDirectory.appendingPathComponent("gc.pid")
        let service = ServiceConfig(
            name: "svc",
            command: ["/bin/sh", "-c", "sleep 60 & echo $! > \(pidFile.path); sleep 60"],
            autoSpawn: false)
        let supervisor = makeSupervisor([service])
        _ = try await supervisor.run("svc")
        var gcPid: pid_t = 0
        for _ in 0..<50 {
            try? await Task.sleep(for: .milliseconds(100))
            if let contents = try? String(contentsOf: pidFile, encoding: .utf8),
            let parsed = pid_t(contents.trimmingCharacters(in: .whitespacesAndNewlines)) { gcPid = parsed; break }
        }

        // Then
        #expect(gcPid > 0, "grandchild pid never recorded — setup failed")
        _ = try await supervisor.shutdown("svc")
        try? await Task.sleep(for: .milliseconds(500))
        let alive = kill(gcPid, 0) == 0
        kill(gcPid, SIGKILL)
        #expect(!alive, "service grandchild survived shutdown — orphaned (bare-pid teardown drift)")
    }
    
    // MARK: - Private
    private func makeSupervisor(
        _ services: [ServiceConfig],
        bus: ServiceBus = ServiceBus(),
        stableUptime: Duration = .seconds(60),
        registrationLimit: Duration = .seconds(10)
    ) -> ServiceSupervisor {
        ServiceSupervisor(
            services: services,
            directory: temporaryDirectory,
            tokenAuthority: TokenAuthority(),
            stableUptime: stableUptime,
            registrationLimit: registrationLimit,
            lastRegistered: { name in await bus.lastRegistered(name) }
        )
    }
    
    private func script(
        _ name: String,
        _ text: String,
        autoSpawn: Bool = true,
        spawnOnSend: Bool = false
    ) -> ServiceConfig {
        ServiceConfig(name: name, command: ["/bin/sh", "-c", text], autoSpawn: autoSpawn, spawnOnSend: spawnOnSend)
    }
    
    private func longRunning(_ name: String, autoSpawn: Bool = true) -> ServiceConfig {
        ServiceConfig(name: name, command: ["/bin/sh", "-c", "sleep 60"],
            autoSpawn: autoSpawn)
    }
    
    private func sentTo(_ name: String) -> ServiceConfig {
        ServiceConfig(name: name, command: ["/bin/sh", "-c", "sleep 60"], autoSpawn: false, spawnOnSend: true)
    }
    
    // One that writes a line once it would hear a signal, and takes half a
    // second to end.
    private func slowToEnd(
        _ name: String,
        ready: URL,
        autoSpawn: Bool = true,
        spawnOnSend: Bool = false
    ) -> ServiceConfig {
        ServiceConfig(
            name: name,
            command: [
                "/bin/sh", "-c",
                "trap 'sleep 0.5; exit 0' TERM; echo ready > '\(ready.path)'; i=0; "
                    + "while [ $i -lt 100 ]; do sleep 0.1; i=$((i+1)); done"
            ],
            autoSpawn: autoSpawn,
            spawnOnSend: spawnOnSend
        )
    }
    
    // The first line a service writes to the file, once it is whole.
    private func waitForLine(in file: URL) async throws -> String {
        let deadline = ContinuousClock.now + .seconds(5)

        while ContinuousClock.now < deadline {
            if let text = try? String(contentsOf: file, encoding: .utf8), let end = text.firstIndex(of: "\n") {
                return String(text[..<end])
            }

            try await Task.sleep(for: .milliseconds(20))
        }

        Issue.record("no line in \(file.lastPathComponent)")

        return ""
    }

    private func waitForState(_ supervisor: ServiceSupervisor, _ name: String,
        _ state: String, timeout: TimeInterval = 20) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let record = await supervisor.statuses().first(where: { status in status.name == name }),
            record.state == state {
                return
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        
        let records = await supervisor.statuses()
        Issue.record("service '\(name)' never reached '\(state)' — statuses: \(records.map { record in (record.name, record.state) })")
    }
}
