//
//  AntigravityStatusTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/31/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("AntigravityStatus Tests")
struct AntigravityStatusTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("agy reports installation and grouped quota sorted shortest window first, with unsupported login")
    func probesInstallationAndGroupedQuota() async throws {
        // Given
        let agy = try FakeAgy()
        defer { agy.remove() }
        let backend = AntigravityBackend(executable: agy.executable.path)
        let store = ProviderStatusStore(
            providers: [ProviderConfig(name: "agy", backend: .antigravity(executable: agy.executable.path))],
            backends: BackendRegistry(["agy": backend]),
            now: { Date(timeIntervalSince1970: 1_798_692_480) }
        )
        
        // When
        let status = try #require(try await store.status().first)
        
        // Then
        #expect(status.installation.state == .known)
        #expect(status.installation.value?.installed == true)
        #expect(status.installation.value?.version == "1.6.7")
        #expect(status.login.state == .unsupported)
        #expect(status.quota.state == .known)
        let groups = try #require(status.quota.value?.groups)
        #expect(groups.map(\.name) == ["Gemini Models", "Claude and GPT models"])
        #expect(groups[0].windows.map(\.window) == ["5h", "7d"])
        #expect(groups[0].windows[0].resetsAt.map(ISO8601.string) == "2026-12-31T08:00:44Z")
        #expect(groups[0].windows[1].resetsAt.map(ISO8601.string) == "2027-01-07T03:00:44Z")
        #expect(groups[1].windows.map(\.window) == ["5h", "7d"])
        #expect(groups[1].windows.map(\.remaining) == [1.0, 1.0])
        #expect(groups[1].windows.map(\.resetsAt) == [nil, nil])
    }
    
    @Test("agy usage timeout and unreadable output keep previous quota and attach error")
    func usageFailureRetainsPreviousQuotaAndAttachesError() async throws {
        // Given
        let agy = try FakeAgy()
        defer { agy.remove() }
        let backend = AntigravityBackend(executable: agy.executable.path)
        let now = LockDate(Date(timeIntervalSince1970: 1_798_692_480))
        let store = ProviderStatusStore(
            providers: [ProviderConfig(name: "agy", backend: .antigravity(executable: agy.executable.path))],
            backends: BackendRegistry(["agy": backend]),
            cacheTTL: .seconds(60),
            probeTimeout: .milliseconds(250),
            now: { now.value }
        )
        let initial = try #require(try await store.status().first)
        
        // When
        try agy.hangUsage()
        now.advance(by: 65)
        let timedOut = try #require(try await store.status().first)
        
        try agy.setUsage("not json")
        now.advance(by: 65)
        let unreadable = try #require(try await store.status().first)
        
        try agy.failUsage("not logged in")
        now.advance(by: 65)
        let failed = try #require(try await store.status().first)
        
        // Then
        #expect(timedOut.quota.state == .known)
        #expect(timedOut.quota.value == initial.quota.value)
        #expect(timedOut.quota.error?.code == .timeout)
        
        #expect(unreadable.quota.state == .known)
        #expect(unreadable.quota.value == initial.quota.value)
        #expect(unreadable.quota.error?.code == .unreadable)
        
        #expect(failed.quota.state == .known)
        #expect(failed.quota.value == initial.quota.value)
        #expect(failed.quota.error?.code == .failed)
        #expect(failed.quota.error?.message == "not logged in")
    }
    
    @Test("concurrent status calls invoke agy usage only once")
    func concurrentCallsInvokeUsageOnce() async throws {
        // Given
        let agy = try FakeAgy()
        defer { agy.remove() }
        let backend = AntigravityBackend(executable: agy.executable.path)
        let store = ProviderStatusStore(
            providers: [ProviderConfig(name: "agy", backend: .antigravity(executable: agy.executable.path))],
            backends: BackendRegistry(["agy": backend])
        )
        
        // When
        try await withThrowingTaskGroup(of: [ProviderStatus].self) { group in
            for _ in 0..<5 {
                group.addTask { try await store.status() }
            }
            
            for try await _ in group {}
        }
        
        // Then
        #expect(agy.usageCalls() == 1)
    }
    
    // MARK: - Public
    // MARK: - Private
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
