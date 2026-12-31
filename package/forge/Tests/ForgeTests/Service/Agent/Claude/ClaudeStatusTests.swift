//
//  ClaudeStatusTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/31/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("ClaudeStatus Tests")
struct ClaudeStatusTests {
    // MARK: - Property
    private let temporary = TemporaryDirectory("claude-status")
    
    // MARK: - Initializer
    // MARK: - Test
    @Test("probeInstallation extracts version number and reports missing executable")
    func probesVersionAndMissingBinary() async throws {
        // Given
        let script = try makeFakeClaude(version: "2.1.358 (Claude Code)")
        let present = ClaudeBackend(executable: script.path)
        let missing = ClaudeBackend(executable: "/nonexistent/claude-\(UUID().uuidString)")
        
        // When
        let installed = try await present.probeInstallation(timeout: .seconds(2))
        let notInstalled = try await missing.probeInstallation(timeout: .seconds(2))
        
        // Then
        #expect(installed.installed == true)
        #expect(installed.version == "2.1.358")
        #expect(notInstalled.installed == false)
        #expect(notInstalled.version == nil)
    }
    
    @Test("probeLogin reads loggedIn, plan, and expiry while stripping email, org, and authMethod")
    func probesLoginWithoutLeakingEmailOrOrganization() async throws {
        // Given
        let authJSON = #"""
        {
          "loggedIn": true,
          "authMethod": "claude.ai",
          "apiProvider": "firstParty",
          "loginExpiresAt": "2027-01-20T12:02:10.229Z",
          "email": "secret-alice@example.com",
          "orgId": "org_secret_123",
          "orgName": "Secret Organization",
          "subscriptionType": "max",
          "planTier": "max_20x",
          "storedLoginOrganizationUuid": "uuid-secret-999"
        }
        """#
        let script = try makeFakeClaude(version: "2.1.358 (Claude Code)", authJSON: authJSON)
        let backend = ClaudeBackend(executable: script.path)
        let store = ProviderStatusStore(
            providers: [ProviderConfig(name: "claude", backend: .claude(executable: script.path))],
            backends: BackendRegistry(["claude": backend])
        )
        
        // When
        let status = try #require(try await store.status().first)
        let jsonText = try status.json().text()
        
        // Then
        #expect(status.login.state == .known)
        #expect(status.login.value?.loggedIn == true)
        #expect(status.login.value?.plan == "max_20x")
        #expect(status.login.value?.expiresAt.map(ISO8601.string) == "2027-01-20T12:02:10Z")
        #expect(status.quota.state == .unknown)
        #expect(!jsonText.contains("secret-alice@example.com"))
        #expect(!jsonText.contains("org_secret_123"))
        #expect(!jsonText.contains("Secret Organization"))
        #expect(!jsonText.contains("uuid-secret-999"))
        #expect(!jsonText.contains("claude.ai"))
    }
    
    @Test("probeLogin falls back to subscriptionType when planTier is absent and handles logged out on exit 1")
    func probesPlanFallbackAndLoggedOut() async throws {
        // Given
        let fallbackScript = try makeFakeClaude(
            version: "2.1.358 (Claude Code)",
            authJSON: #"{"loggedIn":true,"subscriptionType":"pro"}"#
        )
        let loggedOutScript = try makeFakeClaude(
            version: "2.1.358 (Claude Code)",
            authJSON: #"{"loggedIn":false,"planTier":"max_20x"}"#,
            authExitCode: 1
        )
        let unreadableScript = try makeFakeClaude(
            version: "2.1.358 (Claude Code)",
            authJSON: #"not json email=secret-bob@example.com org=SecretOrg"#
        )
        
        // When
        let fallback = try await ClaudeBackend(executable: fallbackScript.path).probeLogin(timeout: .seconds(2))
        let loggedOut = try await ClaudeBackend(executable: loggedOutScript.path).probeLogin(timeout: .seconds(2))
        let unreadable = await #expect(throws: ProviderProbeError.self) {
            _ = try await ClaudeBackend(executable: unreadableScript.path).probeLogin(timeout: .seconds(2))
        }
        
        // Then
        #expect(fallback.loggedIn == true)
        #expect(fallback.plan == "pro")
        #expect(loggedOut.loggedIn == false)
        #expect(loggedOut.plan == nil)
        #expect(loggedOut.expiresAt == nil)
        #expect(unreadable?.code == .unreadable)
        #expect(unreadable?.message.contains("secret-bob@example.com") == false)
        #expect(unreadable?.message.contains("SecretOrg") == false)
    }
    
    @Test("StreamJSON parses rate_limit_event with normalized windows and per-window native status")
    func streamJSONParsesRateLimitEvent() throws {
        // Given
        final class Box: @unchecked Sendable {
            private let lock = NSLock()
            private var value: QuotaSnapshot?
            
            var snapshot: QuotaSnapshot? { lock.withLock { value } }
            
            func set(_ snapshot: QuotaSnapshot) {
                lock.withLock { value = snapshot }
            }
        }
        
        let frame = #"{"type":"rate_limit_event","rate_limit_info":{"status":"allowed_warning","resetsAt":1798851600,"rateLimitType":"seven_day","utilization":0.89,"overageStatus":"rejected","overageDisabledReason":"org_level_disabled","isUsingOverage":false,"surpassedThreshold":0.75,"unifiedWindows":{"five_hour":{"utilization":0.2,"resetsAt":1798780000,"status":"allowed"},"seven_day":{"utilization":0.89,"resetsAt":1798851600,"status":"allowed_warning","surpassedThreshold":0.75}},"usageScopes":{"others":{"secret-org":{"utilization":0.03,"resets_at":1798851600,"at_limit":false}}},"overageEnabled":false},"uuid":"u-1","session_id":"s-1","written_at":"2026-12-31T04:45:50.153Z"}"#
        let box = Box()
        let reader = StreamJSON.Reader(onQuota: { snapshot in box.set(snapshot) })
        
        // When
        reader.feed(line: frame, at: .fixture)
        let quota = try #require(box.snapshot)
        
        // Then
        #expect(ISO8601.string(quota.observedAt) == "2026-12-31T04:45:50Z")
        #expect(quota.groups.count == 1)
        #expect(quota.groups[0].name == nil)
        #expect(quota.groups[0].windows.count == 2)
        let fiveHour = quota.groups[0].windows[0]
        #expect(fiveHour.window == "5h")
        #expect(fiveHour.remaining == 0.8)
        #expect(fiveHour.native == ["status": "allowed"])
        let sevenDay = quota.groups[0].windows[1]
        #expect(sevenDay.window == "7d")
        #expect(sevenDay.remaining == 0.11)
        #expect(sevenDay.resetsAt.map(ISO8601.string) == "2027-01-02T01:00:00Z")
        #expect(sevenDay.native == ["status": "allowed_warning"])
    }
    
    @Test("failed claude turn still records rate_limit_event into provider status store")
    func failedTurnStillRecordsQuota() async throws {
        // Given
        let rateLimitLine = #"{"type":"rate_limit_event","rate_limit_info":{"status":"rejected","resetsAt":1898851600,"rateLimitType":"five_hour","utilization":1.0},"written_at":"2026-12-31T05:00:00Z"}"#
        let script = try makeFakeClaude(
            version: "2.1.358 (Claude Code)",
            authJSON: #"{"loggedIn":true,"planTier":"max_20x"}"#,
            turnOutput: "\(rateLimitLine)\n",
            turnStderr: "rate limit exceeded",
            turnExitCode: 1
        )
        let backend = ClaudeBackend(executable: script.path)
        let registry = BackendRegistry(["claude": backend])
        let store = ProviderStatusStore(
            providers: [ProviderConfig(name: "claude", backend: .claude(executable: script.path))],
            backends: registry,
            now: { Date(timeIntervalSince1970: 1_800_000_000) }
        )
        let service = AgentService(
            executor: AgentExecutor(),
            sessions: SessionStore(directory: try temporary.make("sessions-fail")),
            providerStatus: store,
            configuration: { InvokeConfiguration(backends: registry, compaction: CompactionSettings()) }
        )
        
        // When
        await #expect(throws: BackendNonzeroExit.self) {
            _ = try await service.withSession(AgentSessionSettings(model: "claude")) {
                .string(try await service.send(prompt: "hi"))
            }
        }
        let status = try #require(try await store.status(name: "claude").first)
        
        // Then
        #expect(status.quota.state == .known)
        let window = try #require(status.quota.value?.groups.first?.windows.first)
        #expect(window.window == "5h")
        #expect(window.remaining == 0.0)
        #expect(window.native == ["status": "rejected"])
    }
    
    @Test("turns with env_extra do not record quota into the shared provider status store")
    func envExtraTurnDoesNotPolluteSharedQuota() async throws {
        // Given
        let rateLimitLine = #"{"type":"rate_limit_event","rate_limit_info":{"status":"allowed_warning","resetsAt":1898851600,"rateLimitType":"seven_day","utilization":0.95},"written_at":"2026-12-31T05:00:00Z"}"#
        let resultLine = #"{"type":"result","result":"ok","session_id":"s-1"}"#
        let script = try makeFakeClaude(
            version: "2.1.358 (Claude Code)",
            authJSON: #"{"loggedIn":true}"#,
            turnOutput: "\(rateLimitLine)\n\(resultLine)\n",
            turnExitCode: 0
        )
        let backend = ClaudeBackend(executable: script.path)
        let registry = BackendRegistry(["claude": backend])
        let store = ProviderStatusStore(
            providers: [ProviderConfig(name: "claude", backend: .claude(executable: script.path))],
            backends: registry,
            now: { Date(timeIntervalSince1970: 1_800_000_000) }
        )
        let service = AgentService(
            executor: AgentExecutor(),
            sessions: SessionStore(directory: try temporary.make("sessions-env")),
            providerStatus: store,
            configuration: { InvokeConfiguration(backends: registry, compaction: CompactionSettings()) }
        )
        
        // When
        _ = try await service.withSession(
            AgentSessionSettings(model: "claude", environment: ["CLAUDE_CONFIG_DIR": "/tmp/other"])
        ) {
            .string(try await service.send(prompt: "other account"))
        }
        let afterEnvExtra = try #require(try await store.status(name: "claude").first)
        
        _ = try await service.withSession(AgentSessionSettings(model: "claude")) {
            .string(try await service.send(prompt: "default account"))
        }
        let afterDefault = try #require(try await store.status(name: "claude").first)
        
        // Then
        #expect(afterEnvExtra.quota.state == .unknown)
        #expect(afterDefault.quota.state == .known)
        #expect(afterDefault.quota.value?.groups.first?.windows.first?.remaining == 0.05)
    }
    
    @Test("expired rate limit window drops both remaining and window native status")
    func expiredRateLimitWindowDropsRemainingAndNativeStatus() async throws {
        // Given
        let observed = Date(timeIntervalSince1970: 1_800_000_000)
        let resetAt = observed.addingTimeInterval(3_600)
        let clock = LockDate(observed)
        let rateLimitLine = #"{"type":"rate_limit_event","rate_limit_info":{"status":"rejected","resetsAt":1800003600,"rateLimitType":"five_hour","utilization":1.0},"written_at":"2026-12-31T05:00:00Z"}"#
        let script = try makeFakeClaude(
            version: "2.1.358 (Claude Code)",
            authJSON: #"{"loggedIn":true}"#,
            turnOutput: "\(rateLimitLine)\n",
            turnStderr: "rate limit exceeded",
            turnExitCode: 1
        )
        let backend = ClaudeBackend(executable: script.path)
        let registry = BackendRegistry(["claude": backend])
        let store = ProviderStatusStore(
            providers: [ProviderConfig(name: "claude", backend: .claude(executable: script.path))],
            backends: registry,
            now: { clock.value }
        )
        let service = AgentService(
            executor: AgentExecutor(),
            sessions: SessionStore(directory: try temporary.make("sessions-expire")),
            providerStatus: store,
            configuration: { InvokeConfiguration(backends: registry, compaction: CompactionSettings()) }
        )
        
        await #expect(throws: BackendNonzeroExit.self) {
            _ = try await service.withSession(AgentSessionSettings(model: "claude")) {
                .string(try await service.send(prompt: "hi"))
            }
        }
        
        // When
        let beforeJSON = try #require(try await store.status(name: "claude").first?.json())
        clock.advance(by: 3_600)
        let afterJSON = try #require(try await store.status(name: "claude").first?.json())
        
        // Then
        let beforeWindow = try #require(beforeJSON["quota"]?["groups"]?.arrayValue?.first?["windows"]?.arrayValue?.first)
        #expect(beforeJSON["quota"]?["native"] == nil)
        #expect(beforeWindow["remaining"] == .double(0.0))
        #expect(beforeWindow["native"] == ["status": "rejected"])
        
        let afterWindow = try #require(afterJSON["quota"]?["groups"]?.arrayValue?.first?["windows"]?.arrayValue?.first)
        #expect(afterJSON["quota"]?["native"] == nil)
        #expect(afterWindow["remaining"] == nil)
        #expect(afterWindow["native"] == nil)
        #expect(afterWindow["resets_at"] == .string(ISO8601.string(resetAt)))
    }
    
    @Test("rate_limit_event updates deliver in arrival order even when an earlier handler stalls")
    func rateLimitEventsDeliverInOrderWithoutStaleOverwrite() async throws {
        // Given
        actor OrderRecorder {
            var remainingOrder: [Double?] = []
            
            func append(_ value: Double?) {
                remainingOrder.append(value)
            }
        }
        
        let firstLine = #"{"type":"rate_limit_event","rate_limit_info":{"status":"rejected","resetsAt":1898851600,"rateLimitType":"five_hour","utilization":1.0},"written_at":"2026-12-31T05:00:00Z"}"#
        let secondLine = #"{"type":"rate_limit_event","rate_limit_info":{"status":"allowed","resetsAt":1898851600,"rateLimitType":"five_hour","utilization":0.2},"written_at":"2026-12-31T05:00:01Z"}"#
        let resultLine = #"{"type":"result","result":"ok","session_id":"s-1"}"#
        let script = try makeFakeClaude(
            version: "2.1.358 (Claude Code)",
            turnOutput: "\(firstLine)\n\(secondLine)\n\(resultLine)\n"
        )
        let backend = ClaudeBackend(executable: script.path)
        let store = ProviderStatusStore(
            providers: [ProviderConfig(name: "claude", backend: .claude(executable: script.path))],
            backends: BackendRegistry(["claude": backend]),
            now: { Date(timeIntervalSince1970: 1_800_000_000) }
        )
        let recorder = OrderRecorder()
        let invocation = AgentInvocation(
            id: "inv-order",
            agent: try Agent(model: "claude"),
            prompt: "hi",
            onQuota: { snapshot in
                let remaining = snapshot.groups.first?.windows.first?.remaining
                
                if remaining == 0.0 {
                    try? await Task.sleep(for: .milliseconds(150))
                }
                
                await recorder.append(remaining)
                await store.recordQuota(snapshot, for: "claude")
            }
        )
        
        // When
        _ = try await backend.invoke(invocation)
        let order = await recorder.remainingOrder
        let status = try #require(try await store.status(name: "claude").first)
        
        // Then
        #expect(order == [0.0, 0.8])
        #expect(status.quota.value?.groups.first?.windows.first?.remaining == 0.8)
    }
    
    @Test("in-flight turn from an earlier provider configuration does not record quota after reload")
    func inFlightTurnDoesNotRecordQuotaAfterProviderReload() async throws {
        // Given
        let directory = try temporary.make("reload-inflight")
        let startedFile = directory.appendingPathComponent("started")
        let releaseFile = directory.appendingPathComponent("release")
        let v1Script = directory.appendingPathComponent("claude-v1")
        let v1Body = """
        #!/bin/sh
        if [ "$1" = "--version" ]; then echo "1.0.0"; exit 0; fi
        if [ "$1 $2" = "auth status" ]; then echo '{"loggedIn":true}'; exit 0; fi
        touch '\(startedFile.path)'
        while [ ! -f '\(releaseFile.path)' ]; do sleep 0.02; done
        echo '{"type":"rate_limit_event","rate_limit_info":{"status":"allowed_warning","resetsAt":1898851600,"rateLimitType":"seven_day","utilization":0.9},"written_at":"2026-12-31T05:00:00Z"}'
        echo '{"type":"result","result":"ok","session_id":"s-1"}'
        """
        try v1Body.write(to: v1Script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: v1Script.path)
        
        let v2Script = try makeFakeClaude(version: "2.0.0 (Claude Code)", authJSON: #"{"loggedIn":true}"#)
        let v1Config = BackendConfiguration.claude(executable: v1Script.path)
        let v2Config = BackendConfiguration.claude(executable: v2Script.path)
        let v1Backend = ClaudeBackend(executable: v1Script.path)
        let v2Backend = ClaudeBackend(executable: v2Script.path)
        let store = ProviderStatusStore(
            providers: [ProviderConfig(name: "claude", backend: v1Config)],
            backends: BackendRegistry(["claude": v1Backend]),
            now: { Date(timeIntervalSince1970: 1_800_000_000) }
        )
        let service = AgentService(
            executor: AgentExecutor(),
            sessions: SessionStore(directory: try temporary.make("sessions-reload")),
            providerStatus: store,
            configuration: {
                InvokeConfiguration(
                    backends: BackendRegistry(["claude": v1Backend]),
                    configurations: ["claude": v1Config],
                    compaction: CompactionSettings()
                )
            }
        )
        
        // When
        let turnTask = Task {
            try await service.withSession(AgentSessionSettings(model: "claude")) {
                .string(try await service.send(prompt: "hi"))
            }
        }
        
        while !FileManager.default.fileExists(atPath: startedFile.path) {
            try await Task.sleep(for: .milliseconds(20))
        }
        
        await store.reconcile(
            with: [ProviderConfig(name: "claude", backend: v2Config)],
            backends: BackendRegistry(["claude": v2Backend])
        )
        try Data().write(to: releaseFile)
        _ = try await turnTask.value
        let status = try #require(try await store.status(name: "claude").first)
        
        // Then
        #expect(status.installation.value?.version == "2.0.0")
        #expect(status.quota.state == .unknown)
    }
    
    @Test("probes never write email or organization to responses or daemon logs", .exclusive(.logSink))
    func probesNeverLeakEmailOrOrganizationToLogs() async throws {
        // Given
        let email = "private-user@corp.example"
        let org = "Confidential Corp"
        let authJSON = #"{"loggedIn":true,"email":"\#(email)","orgName":"\#(org)","orgId":"org_private","planTier":"max_20x"}"#
        let okScript = try makeFakeClaude(version: "2.1.358 (Claude Code)", authJSON: authJSON)
        let failScript = try makeFakeClaude(
            version: "2.1.358 (Claude Code)",
            authJSON: "",
            authStderr: "token invalid for \(email)",
            authExitCode: 1
        )
        let store = ProviderStatusStore(
            providers: [
                ProviderConfig(name: "ok", backend: .claude(executable: okScript.path)),
                ProviderConfig(name: "fail", backend: .claude(executable: failScript.path))
            ],
            backends: BackendRegistry([
                "ok": ClaudeBackend(executable: okScript.path),
                "fail": ClaudeBackend(executable: failScript.path)
            ])
        )
        
        // When
        let (jsonText, logText) = try await LogSinkCapture.capture("provider-status-privacy") { capture in
            let statuses = try await store.status()
            let json = try JSONValue.array(statuses.map { status in status.json() }).text()
            let log = (try? String(contentsOf: capture.url, encoding: .utf8)) ?? ""
            
            return (json, log)
        }
        
        // Then
        #expect(!jsonText.contains(email))
        #expect(!jsonText.contains(org))
        #expect(!jsonText.contains("org_private"))
        #expect(!logText.contains(email))
        #expect(!logText.contains(org))
        #expect(!logText.contains("org_private"))
    }
    
    // MARK: - Public
    // MARK: - Private
    private func makeFakeClaude(
        version: String,
        authJSON: String = #"{"loggedIn":true}"#,
        authStderr: String = "",
        authExitCode: Int = 0,
        turnOutput: String = #"{"type":"result","result":"ok","session_id":"s-1"}"# + "\n",
        turnStderr: String = "",
        turnExitCode: Int = 0
    ) throws -> URL {
        let directory = try temporary.make(UUID().uuidString)
        let script = directory.appendingPathComponent("fakeclaude")
        let versionFile = directory.appendingPathComponent("version")
        let authFile = directory.appendingPathComponent("auth")
        let authErrFile = directory.appendingPathComponent("auth.err")
        let turnOutFile = directory.appendingPathComponent("turn.out")
        let turnErrFile = directory.appendingPathComponent("turn.err")
        
        try version.write(to: versionFile, atomically: true, encoding: .utf8)
        try authJSON.write(to: authFile, atomically: true, encoding: .utf8)
        try authStderr.write(to: authErrFile, atomically: true, encoding: .utf8)
        try turnOutput.write(to: turnOutFile, atomically: true, encoding: .utf8)
        try turnStderr.write(to: turnErrFile, atomically: true, encoding: .utf8)
        
        let body = """
        #!/bin/sh
        home=$(dirname "$0")
        if [ "$1" = "--version" ]; then
          cat "$home/version"
          printf '\\n'
          exit 0
        fi
        if [ "$1 $2" = "auth status" ]; then
          cat "$home/auth"
          cat "$home/auth.err" >&2
          exit \(authExitCode)
        fi
        cat "$home/turn.out"
        cat "$home/turn.err" >&2
        exit \(turnExitCode)
        """
        
        try body.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        
        return script
    }
    
    private final class LockDate: @unchecked Sendable {
        private let lock = NSLock()
        private var current: Date
        
        var value: Date { lock.withLock { current } }
        
        init(_ initial: Date) {
            self.current = initial
        }
        
        func advance(by seconds: TimeInterval) {
            lock.withLock { current = current.addingTimeInterval(seconds) }
        }
    }
}
