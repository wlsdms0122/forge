//
//  CodexStatusTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/31/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("CodexStatus Tests")
struct CodexStatusTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("codex reports installation version only, with login and quota unsupported")
    func probesVersionOnly() async throws {
        // Given
        let codex = try FakeCodex(version: "0.179.0")
        defer { codex.remove() }
        let backend = CodexBackend(executable: codex.executable.path)
        let store = ProviderStatusStore(
            providers: [ProviderConfig(name: "codex", backend: .codex(executable: codex.executable.path))],
            backends: BackendRegistry(["codex": backend])
        )
        
        // When
        let status = try #require(try await store.status().first)
        
        // Then
        #expect(status.installation.state == .known)
        #expect(status.installation.value?.installed == true)
        #expect(status.installation.value?.version == "0.179.0")
        #expect(status.login.state == .unsupported)
        #expect(status.quota.state == .unsupported)
    }
    
    // MARK: - Public
    // MARK: - Private
}
