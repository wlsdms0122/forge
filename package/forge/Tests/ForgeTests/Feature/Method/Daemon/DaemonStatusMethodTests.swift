//
//  DaemonStatusMethodTests.swift
//  ForgeTests
//
//  Created by JSilver on 8/8/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("DaemonStatusMethod Tests")
struct DaemonStatusMethodTests {
    // MARK: - Property
    private let temporary = TemporaryDirectory("status")
    
    // MARK: - Initializer
    // MARK: - Test
    @Test("reports all three axes together: daemon, config, and runtime")
    func reportsDaemonConfigAndRuntime() async throws {
        // Given
        let home = try temporary.make("ok")
        defer { try? FileManager.default.removeItem(at: home) }
        let socket = home.appendingPathComponent("forged.sock").path
        let (method, authority) = try makeMethod(home, socket: socket)
        let token = authority.mint(TokenClaims(principal: "system:admin"))
        
        // When
        let result = try await method.handle(request(["token": .string(token)]))
        
        // Then
        let daemon = try #require(result["daemon"]?.objectValue)
        #expect(daemon["instance"]?.stringValue == "test")
        #expect(daemon["socket"]?.stringValue == socket)
        #expect(daemon["pid"] != nil)
        let config = try #require(result["config"]?.objectValue)
        let values = try #require(config["values"]?.arrayValue)
        let socketEntry = try #require(values.first { value in (value["key"]?.stringValue) == "socket" })
        #expect(socketEntry["value"]?.stringValue == socket)
        #expect(socketEntry["source"]?.stringValue == "instance")
        let stateEntry = try #require(values.first { value in (value["key"]?.stringValue) == "state_directory" })
        #expect(stateEntry["value"]?.stringValue == home.appendingPathComponent("state").path)
        #expect(stateEntry["source"]?.stringValue == "instance")
        let runtime = try #require(result["runtime"]?.objectValue)
    }
    
    @Test("A daemon that is ending is neither ready nor starting")
    func endingDaemonIsStopping() async throws {
        // Given
        let home = try temporary.make("ending")
        defer { try? FileManager.default.removeItem(at: home) }
        let (sut, _) = try makeMethod(home, socket: home.appendingPathComponent("forged.sock").path)
        await sut.supervisor.boot()
        let before = try await sut.handle(request([:]))
        
        // When
        await sut.supervisor.beginShutdown()
        
        // Then
        let after = try await sut.handle(request([:]))
        #expect(before["state"] == .string("ready"))
        #expect(after["state"] == .string("stopping"))
    }
    
    @Test("status queries stay open even without a token")
    func worksWithoutToken() async throws {
        // Given
        let home = try temporary.make("notok")
        defer { try? FileManager.default.removeItem(at: home) }
        let (method, authority) = try makeMethod(home, socket: home.appendingPathComponent("forged.sock").path)
        let reload = DaemonReloadMethod(
            configPath: nil,
            instanceHome: home,
            packages: PackageSet(),
            hooks: BackendHookRelay(),
            configSnapshot: method.configSnapshot,
            pool: WorkflowPool(maximumConcurrentSteps: 1),
            supervisor: method.supervisor,
            reloadSchedules: { declared in await method.scheduleStore.reload(with: declared) }
        )
        let router = RPCRouter(methods: DaemonNamespace(status: method, reload: reload).methods, authority: authority)
        
        // When
        let result = try await router.dispatch(request([:]), isOwner: false)
        
        // Then
        #expect(result["daemon"] != nil, "daemon section returned even without a token")
    }
    
    @Test("The file of a schedule that does not read is a reason, and one whose id is written is none")
    func unreadScheduleIsAReason() async throws {
        // Given
        let home = try temporary.make("unread")
        let (sut, _) = try makeMethod(home, socket: "/tmp/s.sock")
        try FileManager.default.createDirectory(at: sut.scheduleStore.directory, withIntermediateDirectories: true)
        try "workflow: [".write(
            to: sut.scheduleStore.directory.appendingPathComponent("torn.yaml"), atomically: true, encoding: .utf8)
        try "workflow: w.yaml\nevery: 1h\n".made().write(
            to: sut.scheduleStore.directory.appendingPathComponent("a.yaml"), atomically: true, encoding: .utf8)
        await sut.supervisor.boot()
        await sut.scheduleStore.reload(with: DeclaredSchedules([
            DeclaredSchedule(
                schedule: Schedule(id: "a", workflow: "x.yaml", trigger: .every(Interval(seconds: 60))),
                file: home, package: nil)
        ]))
        
        // When
        let result = try await sut.handle(request([:]))
        
        // Then
        let reasons = result["reasons"]?.arrayValue ?? []
        #expect(result["state"] == "degraded")
        #expect(reasons.map { reason in reason["schedule"] } == ["torn.yaml"])
        #expect(result["runtime"]?["schedules"] == ["total": 1, "enabled": 1])
    }
    
    @Test("What the policy leaves out is a reason, told after the schedules, until its file is mended")
    func policyLeftOutIsAReason() async throws {
        // Given
        let home = try temporary.make("policy")
        let policy = home.appendingPathComponent("policy")
        let (sut, _) = try makeMethod(home, socket: "/tmp/s.sock")
        try FileManager.default.createDirectory(at: policy, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: sut.scheduleStore.directory, withIntermediateDirectories: true)
        try "workflow: [".write(
            to: sut.scheduleStore.directory.appendingPathComponent("torn.yaml"), atomically: true, encoding: .utf8)
        try "'cli:agent/*': [a.yaml, 'a*b']".write(
            to: policy.appendingPathComponent("b.yaml"), atomically: true, encoding: .utf8)
        try "cli:a.yaml: [".write(to: policy.appendingPathComponent("a.yaml"), atomically: true, encoding: .utf8)
        await sut.supervisor.boot()
        await sut.scheduleStore.reload(with: DeclaredSchedules([]))
        
        // When
        let before = try await sut.handle(request([:]))
        try "'cli:b.yaml': [a.yaml, 'a*b']".write(
            to: policy.appendingPathComponent("b.yaml"), atomically: true, encoding: .utf8)
        try FileManager.default.removeItem(at: policy.appendingPathComponent("a.yaml"))
        let after = try await sut.handle(request([:]))
        
        // Then
        let reasons = before["reasons"]?.arrayValue ?? []
        #expect(before["state"] == "degraded")
        #expect(reasons.map { reason in reason["schedule"] ?? reason["policy"] } == ["torn.yaml", "a.yaml", "b.yaml"])
        #expect(reasons.last?["reason"]?.stringValue?.contains("cli:agent/*") == true)
        let left = after["reasons"]?.arrayValue ?? []
        #expect(left.map { reason in reason["schedule"] ?? reason["policy"] } == ["torn.yaml", "b.yaml"])
        #expect(left.last?["reason"]?.stringValue?.contains("a*b") == true)
    }
    
    @Test("answers with the boot snapshot: values do not evaporate even if the toml is broken at response time")
    func reportsBootSnapshotNotDisk() async throws {
        // Given
        let home = try temporary.make("snapshot-home")
        let configURL = try temporary.write("[pool]\nmaximum_concurrent_steps = 7\n", to: "config.toml")
        let (_, report) = try ConfigLoader.loadResolved(
            configPath: configURL.path, instanceHome: home, environment: [:])
        let authority = TokenAuthority()
        let method = DaemonStatusMethod(
            instance: "test",
            socketPath: "/tmp/s.sock",
            stateDirectory: Instance.stateDirectory(in: home),
            bootedAt: .fixture,
            configSnapshot: ConfigSnapshot(report),
            scheduleStore: ScheduleStore(directory: home.appendingPathComponent("schedule"), standingFile: try temporary.file("standing-\(UUID().uuidString.prefix(6)).json")),
            policyStore: PolicyStore(directory: home.appendingPathComponent("policy")),
            supervisor: ServiceSupervisor(services: [], directory: home, tokenAuthority: authority, lastRegistered: { _ in nil }),
            serviceBus: ServiceBus())
        
        // When
        try "not [valid toml".write(to: configURL, atomically: true, encoding: .utf8)
        let output = try await method.handle(request([:]))
        
        // Then
        let config = try #require(output["config"]?.objectValue)
        let values = try #require(config["values"]?.arrayValue)
        let pool = try #require(
            values.first { value in (value["key"]?.stringValue) == "pool.maximum_concurrent_steps" })
        #expect(pool["value"]?.stringValue == "7", "must be the boot snapshot value, since re-parsing from disk would lose it to the corrupted toml")
    }
    
    // MARK: - Public
    // MARK: - Private
    
    private func makeMethod(_ home: URL, socket: String) throws -> (DaemonStatusMethod, TokenAuthority) {
        let authority = TokenAuthority()
        let method = DaemonStatusMethod(
            instance: "test", socketPath: socket, stateDirectory: Instance.stateDirectory(in: home),
            bootedAt: .fixture,
            configSnapshot: ConfigSnapshot((try? ConfigLoader.loadResolved(configPath: nil, instanceHome: home, environment: [:]).report)
                ?? ConfigReport(tomlPath: nil, entries: [])),
            scheduleStore: ScheduleStore(directory: home.appendingPathComponent("schedule"), standingFile: try temporary.file("standing.json")),
            policyStore: PolicyStore(directory: home.appendingPathComponent("policy")),
            supervisor: ServiceSupervisor(services: [], directory: home, tokenAuthority: authority, lastRegistered: { _ in nil }),
            serviceBus: ServiceBus())
        
        return (method, authority)
    }
    
    private func request(_ parameters: [String: JSONValue]) -> RPCRequest {
        RPCRequest(id: "r-\(UUID().uuidString.prefix(6))", method: "daemon.status", params: parameters)
    }
}
