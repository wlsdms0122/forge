//
//  ProviderConfigTests.swift
//  ForgeTests
//
//  Created by JSilver on 10/30/26.
//

import Foundation
import Testing
@testable import Forge

@Suite("ProviderConfig Tests")
struct ProviderConfigTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("a CLI kind without an executable runs the CLI from PATH", arguments: [
        ("claude", BackendConfiguration.claude(executable: "claude")),
        ("codex", .codex(executable: "codex")),
        ("agy", .antigravity(executable: "agy"))
    ])
    func cliKindDefaultsExecutable(kind: String, backend: BackendConfiguration) throws {
        // When
        let sut = try ProviderConfig(name: "x", kind: kind, settings: [:], apiKey: nil)

        // Then
        #expect(sut.backend == backend)
    }
    
    @Test("openai-compat carries its endpoint and the API key")
    func openAICompatibleCarriesEndpointAndKey() throws {
        // When
        let sut = try ProviderConfig(
            name: "local",
            kind: "openai-compat",
            settings: ["endpoint": "http://localhost:11434/v1"],
            apiKey: "secret"
        )

        // Then
        let endpoint = try #require(URL(string: "http://localhost:11434/v1"))
        #expect(sut.backend == .openAICompatible(endpoint: endpoint, apiKey: "secret"))
    }
    
    @Test(
        "a declaration forge cannot build is refused with what the kind needs",
        arguments: [
            (nil, [:], "'kind' is required, one of claude, codex, agy, openai-compat"),
            ("made-up", [:], "kind 'made-up' is not one of claude, codex, agy, openai-compat"),
            ("openai-compat", [:], "openai-compat requires 'endpoint', the base URL"),
            ("claude", ["exectuable": "/opt/claude"], "claude does not read 'exectuable'; it reads executable"),
            (
                "openai-compat",
                ["endpoint": "http://127.0.0.1:8080", "executable": "x"],
                "openai-compat does not read 'executable'; it reads endpoint"
            )
        ] as [(String?, [String: String], String)]
    )
    func undecodableDeclarationIsRefused(
        kind: String?,
        settings: [String: String],
        message: String
    ) {
        // When
        #expect {
            _ = try ProviderConfig(name: "x", kind: kind, settings: settings, apiKey: nil)
        } throws: { error in
            // Then
            (error as? ProviderDeclarationError)?.message == message
        }
    }
    
    // MARK: - Private
}
