//
//  ProviderStatusStoreTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/31/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("ProviderStatusStore Tests")
struct ProviderStatusStoreTests {
    /// Mutable clock for deterministic TTL and reset-expiry tests.
    private final class MutableClock: @unchecked Sendable {
        // MARK: - Property
        private let lock = NSLock()
        private var current: Date
        
        // MARK: - Initializer
        init(_ initial: Date) {
            self.current = initial
        }
        
        // MARK: - Public
        func now() -> Date { lock.withLock { current } }
        
        func advance(by seconds: TimeInterval) {
            lock.withLock { current = current.addingTimeInterval(seconds) }
        }
        
        // MARK: - Private
    }
    
    /// Configurable stub adopting all active status protocols.
    private final class ProbingStubBackend: InstallationReportingBackend, LoginReportingBackend, QuotaProbingBackend, @unchecked Sendable {
        // MARK: - Property
        private let lock = NSLock()
        private var _installCalls = 0
        private var _loginCalls = 0
        private var _quotaCalls = 0
        private var installHandler: @Sendable (Duration) async throws -> BackendInstallation
        private var loginHandler: @Sendable (Duration) async throws -> BackendLogin
        private var quotaHandler: @Sendable (Duration) async throws -> QuotaSnapshot
        
        var installCalls: Int { lock.withLock { _installCalls } }
        var loginCalls: Int { lock.withLock { _loginCalls } }
        var quotaCalls: Int { lock.withLock { _quotaCalls } }
        
        // MARK: - Initializer
        init(
            installation: @escaping @Sendable (Duration) async throws -> BackendInstallation,
            login: @escaping @Sendable (Duration) async throws -> BackendLogin,
            quota: @escaping @Sendable (Duration) async throws -> QuotaSnapshot
        ) {
            self.installHandler = installation
            self.loginHandler = login
            self.quotaHandler = quota
        }
        
        // MARK: - Public
        func setInstallation(_ handler: @escaping @Sendable (Duration) async throws -> BackendInstallation) {
            lock.withLock { installHandler = handler }
        }
        
        func setQuota(_ handler: @escaping @Sendable (Duration) async throws -> QuotaSnapshot) {
            lock.withLock { quotaHandler = handler }
        }
        
        func invoke(_ invocation: AgentInvocation) async throws -> BackendResponse {
            BackendResponse(text: "ok")
        }
        
        func probeInstallation(timeout: Duration) async throws -> BackendInstallation {
            let handler = lock.withLock { () -> @Sendable (Duration) async throws -> BackendInstallation in
                _installCalls += 1
                
                return installHandler
            }
            
            return try await handler(timeout)
        }
        
        func probeLogin(timeout: Duration) async throws -> BackendLogin {
            let handler = lock.withLock { () -> @Sendable (Duration) async throws -> BackendLogin in
                _loginCalls += 1
                
                return loginHandler
            }
            
            return try await handler(timeout)
        }
        
        func probeQuota(timeout: Duration) async throws -> QuotaSnapshot {
            let handler = lock.withLock { () -> @Sendable (Duration) async throws -> QuotaSnapshot in
                _quotaCalls += 1
                
                return quotaHandler
            }
            
            return try await handler(timeout)
        }
        
        // MARK: - Private
    }
    
    /// Stub reporting installation and passive quota.
    private struct PassiveQuotaBackend: InstallationReportingBackend, QuotaReportingBackend {
        let installation: BackendInstallation
        
        func invoke(_ invocation: AgentInvocation) async throws -> BackendResponse {
            BackendResponse(text: "ok")
        }
        
        func probeInstallation(timeout: Duration) async throws -> BackendInstallation {
            installation
        }
    }
    
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("status caches within 60 seconds and re-probes once 60 seconds pass")
    func cachesWithinTTLAndReprobesAfter() async throws {
        // Given
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let clock = MutableClock(start)
        let backend = ProbingStubBackend(
            installation: { _ in BackendInstallation(installed: true, version: "1.0.0", observedAt: clock.now()) },
            login: { _ in BackendLogin(loggedIn: true, plan: "max_20x", expiresAt: nil, observedAt: clock.now()) },
            quota: { _ in
                QuotaSnapshot(
                    observedAt: clock.now(),
                    groups: [QuotaGroup(windows: [QuotaWindowEntry(window: "5h", remaining: 0.8)])]
                )
            }
        )
        let store = ProviderStatusStore(
            providers: [ProviderConfig(name: "agy", backend: .antigravity(executable: "agy"))],
            backends: BackendRegistry(["agy": backend]),
            cacheTTL: .seconds(60),
            now: { clock.now() }
        )
        
        // When
        _ = try await store.status()
        clock.advance(by: 59)
        _ = try await store.status()
        clock.advance(by: 1)
        _ = try await store.status()
        
        // Then
        #expect(backend.installCalls == 2)
        #expect(backend.loginCalls == 2)
        #expect(backend.quotaCalls == 2)
    }
    
    @Test("concurrent callers coalesce into a single probe per provider")
    func concurrentCallersCoalesceSingleflight() async throws {
        // Given
        let clock = MutableClock(Date(timeIntervalSince1970: 1_800_000_000))
        let backend = ProbingStubBackend(
            installation: { _ in
                try await Task.sleep(for: .milliseconds(80))
                
                return BackendInstallation(installed: true, version: "1.6.7", observedAt: clock.now())
            },
            login: { _ in BackendLogin(loggedIn: true, observedAt: clock.now()) },
            quota: { _ in
                try await Task.sleep(for: .milliseconds(80))
                
                return QuotaSnapshot(
                    observedAt: clock.now(),
                    groups: [QuotaGroup(windows: [QuotaWindowEntry(window: "7d", remaining: 0.9)])]
                )
            }
        )
        let store = ProviderStatusStore(
            providers: [ProviderConfig(name: "agy", backend: .antigravity(executable: "agy"))],
            backends: BackendRegistry(["agy": backend]),
            now: { clock.now() }
        )
        
        // When
        let results = try await withThrowingTaskGroup(of: [ProviderStatus].self) { group in
            for _ in 0..<6 {
                group.addTask { try await store.status() }
            }
            
            var all: [[ProviderStatus]] = []
            
            for try await item in group { all.append(item) }
            
            return all
        }
        
        // Then
        #expect(results.count == 6)
        #expect(backend.installCalls == 1)
        #expect(backend.quotaCalls == 1)
    }
    
    @Test("multiple providers probe concurrently rather than sequentially")
    func multipleProvidersProbeConcurrently() async throws {
        // Given
        actor Barrier {
            private var arrived = 0
            private var waiters: [CheckedContinuation<Void, Never>] = []
            
            func arrive(count target: Int) async {
                arrived += 1
                
                if arrived >= target {
                    let pending = waiters
                    waiters.removeAll()
                    pending.forEach { continuation in continuation.resume() }
                    
                    return
                }
                
                await withCheckedContinuation { continuation in
                    waiters.append(continuation)
                }
            }
        }
        
        let clock = MutableClock(Date(timeIntervalSince1970: 1_800_000_000))
        let barrier = Barrier()
        let makeBarrierBackend = {
            ProbingStubBackend(
                installation: { _ in
                    // Both providers must enter simultaneously to cross the barrier.
                    await barrier.arrive(count: 2)
                    
                    return BackendInstallation(installed: true, version: "1.0.0", observedAt: clock.now())
                },
                login: { _ in BackendLogin(loggedIn: true, observedAt: clock.now()) },
                quota: { _ in QuotaSnapshot(observedAt: clock.now(), groups: []) }
            )
        }
        let first = makeBarrierBackend()
        let second = makeBarrierBackend()
        let store = ProviderStatusStore(
            providers: [
                ProviderConfig(name: "a", backend: .antigravity(executable: "a")),
                ProviderConfig(name: "b", backend: .antigravity(executable: "b"))
            ],
            backends: BackendRegistry(["a": first, "b": second]),
            now: { clock.now() }
        )
        
        // When
        let statuses = try await store.status()
        
        // Then
        #expect(statuses.map(\.name) == ["a", "b"])
        #expect(first.installCalls == 1)
        #expect(second.installCalls == 1)
    }
    
    @Test("probe error keeps previous value in known state and attaches error")
    func probeFailureKeepsPreviousValueAndAttachesError() async throws {
        // Given
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let clock = MutableClock(start)
        let backend = ProbingStubBackend(
            installation: { _ in BackendInstallation(installed: true, version: "1.6.7", observedAt: clock.now()) },
            login: { _ in BackendLogin(loggedIn: true, observedAt: clock.now()) },
            quota: { _ in
                QuotaSnapshot(
                    observedAt: clock.now(),
                    groups: [
                        QuotaGroup(
                            name: "Gemini Models",
                            windows: [
                                QuotaWindowEntry(window: "7d", remaining: 0.91),
                                QuotaWindowEntry(window: "5h", remaining: 0.62)
                            ]
                        )
                    ]
                )
            }
        )
        let store = ProviderStatusStore(
            providers: [ProviderConfig(name: "agy", backend: .antigravity(executable: "agy"))],
            backends: BackendRegistry(["agy": backend]),
            cacheTTL: .seconds(60),
            now: { clock.now() }
        )
        
        // When
        let initial = try #require(try await store.status().first)
        backend.setQuota { _ in throw ProviderProbeError(code: .timeout, message: "timed out after 10s") }
        clock.advance(by: 65)
        let failed = try #require(try await store.status().first)
        
        // Then
        #expect(initial.quota.state == .known)
        #expect(initial.quota.error == nil)
        #expect(initial.quota.value?.groups.first?.windows.map(\.window) == ["5h", "7d"])
        #expect(failed.quota.state == .known)
        #expect(failed.quota.value == initial.quota.value)
        #expect(failed.quota.error == ProviderProbeFailure(code: .timeout, message: "timed out after 10s", at: clock.now()))
    }
    
    @Test("not installed leaves login and active quota unknown without probing them")
    func notInstalledSkipsDependentProbes() async throws {
        // Given
        let clock = MutableClock(Date(timeIntervalSince1970: 1_800_000_000))
        let backend = ProbingStubBackend(
            installation: { _ in BackendInstallation(installed: false, version: nil, observedAt: clock.now()) },
            login: { _ in BackendLogin(loggedIn: true, observedAt: clock.now()) },
            quota: { _ in QuotaSnapshot(observedAt: clock.now(), groups: []) }
        )
        let store = ProviderStatusStore(
            providers: [ProviderConfig(name: "claude", backend: .claude(executable: "claude"))],
            backends: BackendRegistry(["claude": backend]),
            now: { clock.now() }
        )
        
        // When
        let status = try #require(try await store.status().first)
        
        // Then
        #expect(status.installation.state == .known)
        #expect(status.installation.value?.installed == false)
        #expect(status.login.state == .unknown)
        #expect(status.quota.state == .unknown)
        #expect(backend.installCalls == 1)
        #expect(backend.loginCalls == 0)
        #expect(backend.quotaCalls == 0)
    }
    
    @Test("version timeout skips dependent login and quota probes while keeping previous values")
    func versionTimeoutSkipsDependentProbes() async throws {
        // Given
        let clock = MutableClock(Date(timeIntervalSince1970: 1_800_000_000))
        let freshBackend = ProbingStubBackend(
            installation: { _ in throw ProviderProbeError(code: .timeout, message: "timed out after 10s") },
            login: { _ in BackendLogin(loggedIn: true, observedAt: clock.now()) },
            quota: { _ in QuotaSnapshot(observedAt: clock.now(), groups: []) }
        )
        let cachedBackend = ProbingStubBackend(
            installation: { _ in BackendInstallation(installed: true, version: "1.6.7", observedAt: clock.now()) },
            login: { _ in BackendLogin(loggedIn: true, plan: "max_20x", observedAt: clock.now()) },
            quota: { _ in
                QuotaSnapshot(
                    observedAt: clock.now(),
                    groups: [QuotaGroup(windows: [QuotaWindowEntry(window: "5h", remaining: 0.8)])]
                )
            }
        )
        let store = ProviderStatusStore(
            providers: [
                ProviderConfig(name: "cached", backend: .antigravity(executable: "cached")),
                ProviderConfig(name: "fresh", backend: .antigravity(executable: "fresh"))
            ],
            backends: BackendRegistry(["cached": cachedBackend, "fresh": freshBackend]),
            cacheTTL: .seconds(60),
            now: { clock.now() }
        )
        
        // When
        let initial = try await store.status()
        let initialCached = try #require(initial.first { $0.name == "cached" })
        let initialFresh = try #require(initial.first { $0.name == "fresh" })
        
        cachedBackend.setInstallation { _ in throw ProviderProbeError(code: .timeout, message: "timed out after 10s") }
        clock.advance(by: 65)
        let afterTimeout = try #require(try await store.status(name: "cached").first)
        
        // Then
        #expect(initialFresh.installation.state == .unknown)
        #expect(initialFresh.installation.error?.code == .timeout)
        #expect(initialFresh.login.state == .unknown)
        #expect(initialFresh.quota.state == .unknown)
        #expect(freshBackend.installCalls == 1)
        #expect(freshBackend.loginCalls == 0)
        #expect(freshBackend.quotaCalls == 0)
        
        #expect(afterTimeout.installation.state == .known)
        #expect(afterTimeout.installation.value == initialCached.installation.value)
        #expect(afterTimeout.installation.error?.code == .timeout)
        #expect(afterTimeout.login == initialCached.login)
        #expect(afterTimeout.quota == initialCached.quota)
        #expect(cachedBackend.installCalls == 2)
        #expect(cachedBackend.loginCalls == 1)
        #expect(cachedBackend.quotaCalls == 1)
    }
    
    @Test("windows past resets_at drop remaining and native while keeping resets_at and observed_at")
    func expiredResetClearsRemaining() async throws {
        // Given
        let observed = Date(timeIntervalSince1970: 1_800_000_000)
        let resetAt = observed.addingTimeInterval(3_600)
        let clock = MutableClock(observed)
        let backend = PassiveQuotaBackend(
            installation: BackendInstallation(installed: true, version: "2.1.358", observedAt: observed)
        )
        let store = ProviderStatusStore(
            providers: [ProviderConfig(name: "claude", backend: .claude(executable: "claude"))],
            backends: BackendRegistry(["claude": backend]),
            now: { clock.now() }
        )
        await store.recordQuota(
            QuotaSnapshot(
                observedAt: observed,
                groups: [
                    QuotaGroup(windows: [
                        QuotaWindowEntry(
                            window: "7d",
                            remaining: 0.11,
                            resetsAt: resetAt,
                            native: ["status": "allowed_warning"]
                        )
                    ])
                ]
            ),
            for: "claude"
        )
        
        // When
        let beforeReset = try #require(try await store.status().first?.quota.value?.groups.first?.windows.first)
        clock.advance(by: 3_600)
        let atReset = try #require(try await store.status().first?.quota.value?.groups.first?.windows.first)
        
        // Then
        #expect(beforeReset.remaining == 0.11)
        #expect(beforeReset.native == ["status": "allowed_warning"])
        #expect(beforeReset.resetsAt == resetAt)
        #expect(atReset.remaining == nil)
        #expect(atReset.native.isEmpty)
        #expect(atReset.resetsAt == resetAt)
    }
    
    @Test("reconcile drops removed providers, resets changed ones, and keeps unchanged ones")
    func reconcileDropsRemovedAndResetsChangedProviders() async throws {
        // Given
        let clock = MutableClock(Date(timeIntervalSince1970: 1_800_000_000))
        let keptBackend = ProbingStubBackend(
            installation: { _ in BackendInstallation(installed: true, version: "1.0.0", observedAt: clock.now()) },
            login: { _ in BackendLogin(loggedIn: true, observedAt: clock.now()) },
            quota: { _ in
                QuotaSnapshot(
                    observedAt: clock.now(),
                    groups: [QuotaGroup(windows: [QuotaWindowEntry(window: "5h", remaining: 0.5)])]
                )
            }
        )
        let changedBefore = ProbingStubBackend(
            installation: { _ in BackendInstallation(installed: true, version: "1.0.0", observedAt: clock.now()) },
            login: { _ in BackendLogin(loggedIn: true, observedAt: clock.now()) },
            quota: { _ in
                QuotaSnapshot(
                    observedAt: clock.now(),
                    groups: [QuotaGroup(windows: [QuotaWindowEntry(window: "5h", remaining: 0.2)])]
                )
            }
        )
        let changedAfter = ProbingStubBackend(
            installation: { _ in BackendInstallation(installed: true, version: "2.0.0", observedAt: clock.now()) },
            login: { _ in BackendLogin(loggedIn: true, observedAt: clock.now()) },
            quota: { _ in
                QuotaSnapshot(
                    observedAt: clock.now(),
                    groups: [QuotaGroup(windows: [QuotaWindowEntry(window: "5h", remaining: 0.9)])]
                )
            }
        )
        let store = ProviderStatusStore(
            providers: [
                ProviderConfig(name: "kept", backend: .claude(executable: "/bin/kept")),
                ProviderConfig(name: "changed", backend: .claude(executable: "/bin/old")),
                ProviderConfig(name: "removed", backend: .openAICompatible(endpoint: URL(string: "http://localhost:11434/v1")!, apiKey: nil))
            ],
            backends: BackendRegistry(["kept": keptBackend, "changed": changedBefore, "removed": StubBackend()]),
            now: { clock.now() }
        )
        _ = try await store.status()
        
        // When
        await store.reconcile(
            with: [
                ProviderConfig(name: "kept", backend: .claude(executable: "/bin/kept")),
                ProviderConfig(name: "changed", backend: .claude(executable: "/bin/new"))
            ],
            backends: BackendRegistry(["kept": keptBackend, "changed": changedAfter])
        )
        let after = try await store.status()
        
        // Then
        #expect(after.map(\.name) == ["changed", "kept"])
        #expect(keptBackend.installCalls == 1)
        #expect(changedAfter.installCalls == 1)
        #expect(after.first { $0.name == "changed" }?.installation.value?.version == "2.0.0")
        await #expect(throws: BackendNotRegistered.self) {
            _ = try await store.status(name: "removed")
        }
    }
    
    // MARK: - Public
    // MARK: - Private
}
