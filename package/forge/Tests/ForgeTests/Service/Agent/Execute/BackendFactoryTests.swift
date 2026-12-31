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
    @Test("the claude kind builds a claude backend")
    func claudeKindMakesClaudeBackend() {
        // Given
        let configuration = BackendConfiguration.claude(executable: "claude")
        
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
    
    @Test("the codex kind builds a codex backend")
    func codexKindMakesCodexBackend() {
        // Given
        let configuration = BackendConfiguration.codex(executable: "codex")
        
        // When
        let sut = BackendFactory.make(configuration, permissions: [], hooks: BackendHookRelay())
        
        // Then
        #expect(sut is CodexBackend, "got \(sut)")
    }
    
    @Test("a backend takes a permission that says something for its kind, and refuses one that says nothing", arguments: [
        BackendConfiguration.claude(executable: "claude"),
        .codex(executable: "codex"),
        .antigravity(executable: "agy"),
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
            words: [.claude: ["--claude"], .codex: ["--codex"], .antigravity: ["--agy"], .openAICompatible: ["git *"]]
        )
        let agent = try Agent(model: nil, permission: "review")
        let hooks = BackendHookRelay()
        
        // When
        let claude = BackendFactory.make(.claude(executable: "claude"), permissions: [permission], hooks: hooks)
        let codex = BackendFactory.make(.codex(executable: "codex"), permissions: [permission], hooks: hooks)
        let agy = BackendFactory.make(.antigravity(executable: "agy"), permissions: [permission], hooks: hooks)
        let local = BackendFactory.make(
            .openAICompatible(endpoint: Self.endpoint, apiKey: nil),
            permissions: [permission],
            hooks: hooks
        )
        
        // Then
        #expect(try (claude as? ClaudeBackend)?.translator.translate(agent).permissionArguments == ["--claude"])
        #expect(try (codex as? CodexBackend)?.translator.translate(agent).permissionArguments == ["--codex"])
        #expect((codex as? CodexBackend)?.hooks === hooks)
        #expect(try (agy as? AntigravityBackend)?.translator.translate(agent).permissionArguments == ["--agy"])
        #expect(
            try (local as? AgentLoopBackend)?.translator.translate(agent).commandAuthorization
                == CommandAuthorizationPolicy(patterns: ["git *"])
        )
    }
    
    // MARK: - Public
    // MARK: - Private
}
