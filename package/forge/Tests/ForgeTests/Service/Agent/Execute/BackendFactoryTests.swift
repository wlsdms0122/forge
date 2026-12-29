//
//  BackendFactoryTests.swift
//  ForgeTests
//
//  Created by JSilver on 8/8/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("BackendFactory Tests")
struct BackendFactoryTests {
    // MARK: - Property
    private static let endpoint = URL(fileURLWithPath: "/v1")
    
    // MARK: - Initializer
    // MARK: - Test
    @Test("the claude-cli kind builds a claude backend")
    func claudeCLIKindMakesClaudeBackend() {
        // Given
        let configuration = BackendConfiguration.claudeCLI(executable: "claude")
        
        // When
        let sut = BackendFactory.make(configuration, permissions: [], hooks: BackendHookRelay())
        
        // Then
        #expect(sut is ClaudeBackend, "got \(sut)")
    }
    
    @Test("the openai-compat kind builds an agent loop backend over the matching transport")
    func openAICompatibleKindMakesAgentLoopBackend() {
        // Given
        let configuration = BackendConfiguration.openAICompatible(endpoint: Self.endpoint, apiKey: nil)
        
        // When
        let sut = BackendFactory.make(configuration, permissions: [], hooks: BackendHookRelay())
        
        // Then
        #expect((sut as? AgentLoopBackend)?.transport is OpenAICompatibleTransport, "got \(sut)")
    }
    
    @Test("the codex-cli kind builds a codex backend")
    func codexCLIKindMakesCodexBackend() {
        // Given
        let configuration = BackendConfiguration.codexCLI(executable: "codex")
        
        // When
        let sut = BackendFactory.make(configuration, permissions: [], hooks: BackendHookRelay())
        
        // Then
        #expect(sut is CodexBackend, "got \(sut)")
    }
    
    @Test("a backend takes a permission that says something for its kind, and refuses one that says nothing", arguments: [
        BackendConfiguration.claudeCLI(executable: "claude"),
        .codexCLI(executable: "codex"),
        .openAICompatible(endpoint: endpoint, apiKey: nil)
    ])
    func backendTakesThePermissionsOfItsKind(configuration: BackendConfiguration) throws {
        // Given
        let others = BackendKind.allCases.filter { kind in kind != configuration.kind }
        let permissions = [
            try Permission(name: "said", words: [configuration.kind: []]),
            try Permission(name: "unsaid", words: Dictionary(uniqueKeysWithValues: others.map { kind in (kind, []) }))
        ]
        
        // When
        let sut = BackendFactory.make(configuration, permissions: permissions, hooks: BackendHookRelay())
        
        // Then
        #expect(throws: Never.self) { try sut.validate(Agent(model: nil, permission: "said")) }
        #expect(throws: Never.self) { try sut.validate(Agent(model: nil)) }
        #expect(throws: AgentValidationError.self) { try sut.validate(Agent(model: nil, permission: "unsaid")) }
        #expect(throws: AgentValidationError.self) { try sut.validate(Agent(model: nil, permission: "unheard")) }
    }
    
    @Test("each backend is handed the words of its own kind")
    func backendIsHandedItsOwnWords() throws {
        // Given
        let permission = try Permission(
            name: "review",
            words: [.claudeCLI: ["--claude"], .codexCLI: ["--codex"], .openAICompatible: ["git *"]]
        )
        let agent = try Agent(model: nil, permission: "review")
        let hooks = BackendHookRelay()
        
        // When
        let claude = BackendFactory.make(.claudeCLI(executable: "claude"), permissions: [permission], hooks: hooks)
        let codex = BackendFactory.make(.codexCLI(executable: "codex"), permissions: [permission], hooks: hooks)
        let local = BackendFactory.make(
            .openAICompatible(endpoint: Self.endpoint, apiKey: nil),
            permissions: [permission],
            hooks: hooks
        )
        
        // Then
        #expect(try (claude as? ClaudeBackend)?.translator.translate(agent).permissionArguments == ["--claude"])
        #expect(try (codex as? CodexBackend)?.translator.translate(agent).permissionArguments == ["--codex"])
        #expect((codex as? CodexBackend)?.hooks === hooks)
        #expect(
            try (local as? AgentLoopBackend)?.translator.translate(agent).commandAuthorization
                == CommandAuthorizationPolicy(patterns: ["git *"])
        )
    }
    
    // MARK: - Public
    // MARK: - Private
}
