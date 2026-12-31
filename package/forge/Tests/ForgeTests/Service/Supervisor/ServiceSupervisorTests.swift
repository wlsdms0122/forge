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
        let binary = (SubprocessEnv.executablePath() as NSString).deletingLastPathComponent
        #expect(path == "\(binary):/declared:/usr/bin:/bin")
    }

    // MARK: - crash loop
    @Test("The first wait after a crash is no longer than the longest one")
    func firstWaitStaysWithinTheMaximum() async throws {
        // Given
        let supervisor = makeSupervisor([
            ServiceConfig(
                name: "crasher",
                command: ["/bin/sh", "-c", "exit 7"],
                autoSpawn: false,
                restart: .init(backoffInitial: .seconds(60), backoffMax: .milliseconds(10), crashLoopLimit: 3)
            )
        ])

        // When
        _ = try await supervisor.run("crasher")

        // Then
        try await waitForState(supervisor, "crasher", "failed")
        await supervisor.stopAll()
    }

    @Test("Repeated crashes transition to failed and stop restarting")
    func crashLoopTransitionsToFailed() async throws {
        // Given
        let spec = ServiceConfig(
            name: "crasher",
            command: ["/bin/sh", "-c", "exit 7"],
            autoSpawn: false,
            restart: .init(backoffInitial: .milliseconds(10),
                backoffMax: .milliseconds(20),
                crashLoopLimit: 3,
                stableUptime: .seconds(60))
        )
        let supervisor = makeSupervisor([spec])

        // When
        _ = try await supervisor.run("crasher")
        try await waitForState(supervisor, "crasher", "failed")
        let records = await supervisor.statuses()

        // Then
        let record = try #require(records.first { record in record.name == "crasher" })
        #expect(record.consecutiveCrashes == 3)
        #expect(record.lastExitCode == 7)
        _ = try await supervisor.run("crasher")
        try await waitForState(supervisor, "crasher", "failed")
    }
    
    @Test("A service that crashed once is restarted")
    func crashedServiceRestarts() async throws {
        // Given
        let marker = temporaryDirectory.appendingPathComponent("ran-once").path
        let spec = ServiceConfig(
            name: "flaky",
            command: ["/bin/sh", "-c",
            "if [ -f \(marker) ]; then sleep 60; else touch \(marker); exit 1; fi"],
            autoSpawn: false,
            restart: .init(backoffInitial: .milliseconds(10),
                backoffMax: .milliseconds(20),
                crashLoopLimit: 5,
                stableUptime: .seconds(60))
        )
        let supervisor = makeSupervisor([spec])
        _ = try await supervisor.run("flaky")
        let deadline = Date().addingTimeInterval(5)
        var record: ServiceStatusRecord?
        while Date() < deadline {
            let records = await supervisor.statuses()
            if let result = records.first(where: { record in record.name == "flaky" }),
            result.state == "running", result.consecutiveCrashes == 1 {
                record = result
                break
            }
            try await Task.sleep(for: .milliseconds(50))
        }

        // Then
        #expect(record != nil, "service must be running again after one crash")
        _ = try await supervisor.shutdown("flaky")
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
        let supervisor = ServiceSupervisor(services: [], directory: directory, tokenAuthority: TokenAuthority())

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
    private func makeSupervisor(_ services: [ServiceConfig]) -> ServiceSupervisor {
        ServiceSupervisor(
            services: services,
            directory: temporaryDirectory,
            tokenAuthority: TokenAuthority()
        )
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
        _ state: String, timeout: TimeInterval = 5) async throws {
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
