//
//  ProviderProbeTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/31/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("ProviderProbe Tests")
struct ProviderProbeTests {
    // MARK: - Property
    private let temporary = TemporaryDirectory("provider-probe")
    
    // MARK: - Initializer
    // MARK: - Test
    @Test("versionNumber extracts only the version number from backend outputs", arguments: [
        ("2.1.358 (Claude Code)\n", "2.1.358"),
        ("1.6.7\n", "1.6.7"),
        ("codex-cli 0.179.0\n", "0.179.0"),
        ("v2.0.0-beta.1 (dev)\n", "2.0.0-beta.1"),
        ("no version here\n", nil),
        ("", nil)
    ])
    func extractsVersionNumber(output: String, expected: String?) {
        // Given
        // When
        let version = ProviderProbe.versionNumber(in: output)
        
        // Then
        #expect(version == expected)
    }
    
    @Test("missing executable reports installed false without error")
    func missingExecutableReportsNotInstalled() async throws {
        // Given
        let missing = "/nonexistent/path/to/backend-\(UUID().uuidString)"
        
        // When
        let installation = try await ProviderProbe.probeVersion(executable: missing, timeout: .seconds(2))
        
        // Then
        #expect(installation.installed == false)
        #expect(installation.version == nil)
    }
    
    @Test("unreadable version output throws unreadable error without dumping raw stdout")
    func unreadableVersionThrowsUnreadable() async throws {
        // Given
        let script = try makeScript("#!/bin/sh\necho 'alice@example.com org=Acme'\n")
        
        // When
        let error = await #expect(throws: ProviderProbeError.self) {
            _ = try await ProviderProbe.probeVersion(executable: script.path, timeout: .seconds(2))
        }
        
        // Then
        #expect(error?.code == .unreadable)
        #expect(error?.message.contains("alice@example.com") == false)
        #expect(error?.message.contains("Acme") == false)
    }
    
    @Test("nonzero exit throws failed error with redacted stderr first line")
    func nonzeroExitRedactsEmailAndDropsJSON() async throws {
        // Given
        let emailScript = try makeScript("#!/bin/sh\necho 'auth failed for alice@example.com' >&2\necho 'second line' >&2\nexit 1\n")
        let jsonScript = try makeScript("#!/bin/sh\necho '{\"email\":\"alice@example.com\",\"plan\":\"max\"}' >&2\nexit 2\n")
        
        // When
        let first = await #expect(throws: ProviderProbeError.self) {
            _ = try await ProviderProbe.probeVersion(executable: emailScript.path, timeout: .seconds(2))
        }
        let second = await #expect(throws: ProviderProbeError.self) {
            _ = try await ProviderProbe.probeVersion(executable: jsonScript.path, timeout: .seconds(2))
        }
        
        // Then
        #expect(first?.code == .failed)
        #expect(first?.message == "auth failed for <redacted>")
        #expect(first?.message.contains("alice@example.com") == false)
        #expect(second?.code == .failed)
        #expect(second?.message == "exit 2")
        #expect(second?.message.contains("alice@example.com") == false)
    }
    
    @Test("hanging probe command times out and terminates its process group")
    func hangingCommandTimesOutAndIsTerminated() async throws {
        // Given
        let directory = try temporary.make("hang")
        let pidFile = directory.appendingPathComponent("child.pid")
        let script = try makeScript(
            "#!/bin/sh\nsleep 30 &\necho $! > '\(pidFile.path)'\nwait\n"
        )
        
        // When
        let error = await #expect(throws: ProviderProbeError.self) {
            _ = try await ProviderProbe.run(executable: script.path, arguments: [], timeout: .milliseconds(250))
        }
        
        // Then
        #expect(error?.code == .timeout)
        
        try? await Task.sleep(for: .milliseconds(150))
        
        if
            let text = try? String(contentsOf: pidFile, encoding: .utf8),
            let pid = pid_t(text.trimmingCharacters(in: .whitespacesAndNewlines))
        {
            #expect(kill(pid, 0) != 0, "grandchild process \(pid) survived probe timeout")
        }
    }
    
    // MARK: - Public
    // MARK: - Private
    private func makeScript(_ body: String) throws -> URL {
        let directory = try temporary.make(UUID().uuidString)
        let script = directory.appendingPathComponent("probe.sh")
        
        try body.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        
        return script
    }
}
