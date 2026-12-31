//
//  DaemonReloadMethodTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/25/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("DaemonReloadMethod Tests")
struct DaemonReloadMethodTests {
    /// A daemon's configuration, read from a file as `serve` reads it.
    private struct Harness {
        // MARK: - Property
        let file: URL
        let snapshot: ConfigSnapshot
        let pool: WorkflowPool
        let supervisor: ServiceSupervisor
        let sut: DaemonReloadMethod
        
        // MARK: - Initializer
        init(_ text: String, in home: URL) throws {
            file = home.appendingPathComponent("config.toml")
            
            try text.write(to: file, atomically: true, encoding: .utf8)
            
            let hooks = BackendHookRelay()
            let (config, report) = try ConfigLoader.loadResolved(instanceHome: home)
            
            snapshot = ConfigSnapshot(report, invoke: try config.invokeConfiguration(hooks: hooks))
            pool = WorkflowPool(
                maximumConcurrentSteps: config.pool.maximumConcurrentSteps,
                maximumActiveRuns: config.pool.maximumActiveRuns
            )
            supervisor = ServiceSupervisor(
                services: config.services,
                directory: home.appendingPathComponent("services"),
                tokenAuthority: TokenAuthority(),
                lastRegistered: { _ in nil }
            )
            
            let schedules = ScheduleStore(
                directory: home.appendingPathComponent("schedule"),
                standingFile: home.appendingPathComponent("schedule-standing.json")
            )
            
            sut = DaemonReloadMethod(
                configPath: nil,
                instanceHome: home,
                packages: PackageSet(),
                hooks: hooks,
                configSnapshot: snapshot,
                pool: pool,
                supervisor: supervisor,
                reloadSchedules: { declared in await schedules.reload(with: declared) }
            )
        }
        
        // MARK: - Public
        func write(_ text: String) throws {
            try text.write(to: file, atomically: true, encoding: .utf8)
        }
        
        func reload(as principal: String = "system:admin") async throws -> JSONValue {
            try await sut.handle(
                RPCRequest(id: "r", method: "daemon.reload", params: [:]),
                claims: TokenClaims(principal: principal)
            )
        }
        
        func value(_ key: String) async -> String? {
            await snapshot.report.entries.first { entry in entry.key == key }?.value
        }
        
        // MARK: - Private
    }
    
    // MARK: - Property
    private let temporary = TemporaryDirectory("reload")
    
    // MARK: - Initializer
    // MARK: - Test
    @Test("An open invoke keeps its backend and what its permission means, and the next takes the file's")
    func openInvokeKeepsItsBackendAndPermission() async throws {
        // Given
        let before = try FakeCodex()
        let after = try FakeCodex()
        
        defer {
            before.remove()
            after.remove()
        }
        
        let changed = Self.review(on: after, as: "--after")
        let harness = try Harness(Self.review(on: before, as: "--before"), in: try temporary.make("invoke"))
        let agent = AgentService(
            executor: AgentExecutor(),
            sessions: SessionStore(directory: try temporary.make("sessions")),
            configuration: { await harness.snapshot.invoke }
        )
        let settings = AgentSessionSettings(permission: "review")
        
        // When
        _ = try await agent.withSession(settings) {
            _ = try await agent.send(prompt: "one")
            
            try harness.write(changed)
            _ = try await harness.reload()
            
            return .string(try await agent.send(prompt: "two"))
        }
        _ = try await agent.withSession(settings) { .string(try await agent.send(prompt: "three")) }
        
        // Then
        let earlier = try before.calls().map(\.arguments)
        let later = try after.calls().map(\.arguments)
        
        #expect(earlier.count == 2)
        #expect(earlier.allSatisfy { arguments in arguments.contains("--before") })
        #expect(later.count == 1)
        #expect(later.allSatisfy { arguments in arguments.contains("--after") && !arguments.contains("--before") })
    }
    
    @Test("The answer names the keys put in force, those that wait and the services, and the next one those that wait alone")
    func answersWithWhatChanged() async throws {
        // Given
        let harness = try Harness(
            """
            [session]
            context_limit = 1000
            retention_days = 3

            [service.old]
            command = ["/bin/sh", "-c", "sleep 60"]
            auto_spawn = false

            [service.kept]
            command = ["/bin/sh", "-c", "sleep 60"]
            auto_spawn = false
            """,
            in: try temporary.make("answer")
        )
        
        try harness.write(
            """
            [session]
            context_limit = 2000
            retention_days = 4

            [service.new]
            command = ["/bin/sh", "-c", "sleep 60"]
            auto_spawn = false

            [service.kept]
            command = ["/bin/sh", "-c", "sleep 60"]
            auto_spawn = false
            environment = { MODE = "loud" }
            """
        )
        
        // When
        let first = try await harness.reload()
        let second = try await harness.reload()
        
        // Then
        #expect(first == [
            "applied": ["service.kept", "service.new", "service.old", "session.context_limit"],
            "restart": ["session.retention_days"],
            "skipped": [],
            "services": ["added": ["new"], "removed": ["old"], "changed": ["kept"]],
            "schedules": ["added": [], "removed": [], "changed": []]
        ])
        #expect(second == [
            "applied": [],
            "restart": ["session.retention_days"],
            "skipped": [],
            "services": ["added": [], "removed": [], "changed": []],
            "schedules": ["added": [], "removed": [], "changed": []]
        ])
        #expect(await harness.value("session.context_limit") == "2000")
        #expect(await harness.value("session.retention_days") == "3")
        #expect(await harness.snapshot.invoke.compaction.contextLimit == 2000)
    }
    
    @Test("The caps of [pool] are in force at once, and one the file leaves out is the default")
    func capsAreInForceAtOnce() async throws {
        // Given
        let harness = try Harness(
            "[pool]\nmaximum_concurrent_steps = 3\nmaximum_active_runs = 5\n",
            in: try temporary.make("pool")
        )
        
        try harness.write("[pool]\nmaximum_concurrent_steps = 7\nmaximum_active_runs = 9\n")
        
        // When
        let raised = try await harness.reload()
        let health = await harness.pool.health()
        
        try harness.write("[pool]\n")
        
        let defaulted = try await harness.reload()
        
        // Then
        #expect(raised["applied"] == ["pool.maximum_active_runs", "pool.maximum_concurrent_steps"])
        #expect(raised["restart"] == [])
        #expect(health.slotsMax == 7)
        #expect(health.runCap == 9)
        #expect(defaulted["applied"] == ["pool.maximum_active_runs", "pool.maximum_concurrent_steps"])
        #expect(await harness.pool.health().slotsMax == 10)
        #expect(await harness.pool.health().runCap == 256)
        #expect(await harness.value("pool.maximum_concurrent_steps") == "10")
    }
    
    @Test("Every key of [directory], [log] and [interceptors] waits for a restart")
    func tablesReadAtStartWait() async throws {
        // Given
        let harness = try Harness("", in: try temporary.make("start"))
        
        try harness.write(
            """
            [directory]
            working = "elsewhere"
            policy = "rules"

            [log]
            jsonl = "a.jsonl"
            error = "a.log"
            maximum_bytes = 1

            [interceptors]
            logging = false
            """
        )
        
        // When
        let answer = try await harness.reload()
        
        // Then
        #expect(answer["applied"] == [])
        #expect(answer["restart"] == [
            "directory.policy", "directory.working", "interceptors.logging", "log.error", "log.jsonl",
            "log.maximum_bytes"
        ])
    }
    
    @Test("A table that declares nothing is in the answer with what it lacks")
    func answersWithSkippedTables() async throws {
        // Given
        let harness = try Harness("", in: try temporary.make("skipped"))
        
        try harness.write("[provider.local]\nkind = \"openai-compat\"\n\n[service.mute]\nauto_spawn = true\n")
        
        // When
        let answer = try await harness.reload()
        
        // Then
        #expect(answer["skipped"] == [
            ["table": "provider.local", "reason": "openai-compat requires 'endpoint', the base URL"],
            ["table": "service.mute", "reason": "'command' (non-empty string array) required"]
        ])
    }
    
    @Test(
        "A file serve would refuse is refused, and the services and the configuration stay as they were",
        arguments: [
            "[session]\nunheard = 1\n",
            "[pool]\nmaximum_concurrent_steps = 1\nunheard = 1\n",
            "[session]\ncompaction_prompt = \"gone.md\"\n",
            "[permission.review]\nclaude = [\"--model\", \"opus\"]\n",
            "not [valid toml"
        ]
    )
    func refusedFileChangesNothing(refused: String) async throws {
        // Given
        let harness = try Harness(
            "[session]\ncontext_limit = 1000\n\n[service.old]\ncommand = [\"/bin/sh\", \"-c\", \"sleep 60\"]\n",
            in: try temporary.make("refused")
        )
        
        await harness.supervisor.boot()
        
        let running = try await harness.supervisor.run("old")
        
        // The rest of the file is one that would drop the service.
        try harness.write("[service.new]\ncommand = [\"/bin/sh\", \"-c\", \"sleep 60\"]\n\n" + refused)
        
        // When
        await #expect(throws: ConfigError.self) { _ = try await harness.reload() }
        
        // Then
        let statuses = await harness.supervisor.statuses()
        
        #expect(running.pid != nil)
        #expect(statuses.map(\.name) == ["old"])
        #expect(statuses.first?.pid == running.pid)
        #expect(await harness.value("session.context_limit") == "1000")
        #expect(await harness.snapshot.invoke.compaction.contextLimit == 1000)
        #expect(await harness.pool.configuredSlots == 10)
        
        await harness.supervisor.stopAll()
    }
    
    @Test("A reload that comes during another reads the file once that one is over")
    func reloadsRunInTurn() async throws {
        // Given
        let home = try temporary.make("turns")
        let ready = home.appendingPathComponent("ready")
        let harness = try Harness(
            """
            [service.slow]
            command = ["/bin/sh", "-c", "trap 'sleep 1; exit 0' TERM; echo > '\(ready.path)'; while :; do sleep 0.1; done"]
            """,
            in: home
        )
        
        func declaring(_ name: String) -> String {
            "[service.\(name)]\ncommand = [\"/bin/sh\", \"-c\", \"sleep 60\"]\nauto_spawn = false\n"
        }
        
        await harness.supervisor.boot()
        
        while !FileManager.default.fileExists(atPath: ready.path) { try await Task.sleep(for: .milliseconds(20)) }
        
        // When
        try harness.write(declaring("first"))
        
        async let first = harness.reload()
        
        while await harness.supervisor.statuses().map(\.name) != ["first"] { await Task.yield() }
        
        try harness.write(declaring("early"))
        
        async let second = harness.reload()
        
        try await Task.sleep(for: .milliseconds(200))
        try harness.write(declaring("late"))
        
        // Then
        #expect(try await first["services"] == ["added": ["first"], "removed": ["slow"], "changed": []])
        #expect(try await second["services"] == ["added": ["late"], "removed": ["first"], "changed": []])
    }
    
    @Test("A service token may not reload the daemon")
    func serviceTokenIsRefused() async throws {
        // Given
        let harness = try Harness("", in: try temporary.make("token"))
        
        // When
        let refusal = await #expect(throws: ProtocolError.self) {
            _ = try await harness.reload(as: "service:jira")
        }
        
        // Then
        #expect(refusal?.message.contains("daemon.reload") == true, "\(refusal?.message ?? "")")
    }
    
    // MARK: - Public
    // MARK: - Private
    /// A config whose permission `review` is one word on the one codex backend.
    private static func review(on codex: FakeCodex, as word: String) -> String {
        """
        [provider.codex]
        kind = "codex"
        executable = "\(codex.executable.path)"

        [permission.review]
        codex = ["\(word)"]
        """
    }
}
