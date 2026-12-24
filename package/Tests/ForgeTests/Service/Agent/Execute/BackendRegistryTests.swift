//
//  BackendRegistryTests.swift
//  ForgeTests
//
//  Created by JSilver on 8/8/26.
//

@testable import Forge
import Testing

@Suite("BackendRegistry Tests")
struct BackendRegistryTests {
    private struct TaggedBackend: Backend {
        let tag: String
        func invoke(_ invocation: AgentInvocation) async throws -> BackendResponse {
            BackendResponse(text: "from:\(tag)", usage: nil, toolEvents: [], stdoutLength: 0, durationMs: 1)
        }
    }
    
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("finds a backend by provider name")
    func resolvesByProvider() async throws {
        // Given
        let sut = BackendRegistry([
            "claude": TaggedBackend(tag: "claude"),
            "codex": TaggedBackend(tag: "codex")
        ])
        
        // When
        let claude = try sut.resolve(provider: "claude")
        let codex = try sut.resolve(provider: "codex")
        
        // Then
        #expect(try await claude.invoke(makeInv(provider: "claude")).text == "from:claude")
        #expect(try await codex.invoke(makeInv(provider: "codex")).text == "from:codex")
    }
    
    @Test("unknown providers throw")
    func unknownProviderThrows() throws {
        // Given
        let sut = BackendRegistry(["claude": TaggedBackend(tag: "claude")])
        
        // When
        let error = try #require(throws: BackendNotRegistered.self) {
            try sut.resolve(provider: "unregistered")
        }
        
        // Then
        #expect(error.message.contains("unregistered"), "the message names the missing provider: \(error.message)")
        #expect(error.message.contains("claude"), "the message lists the registered ones: \(error.message)")
    }
    
    @Test("a model that names no provider resolves to the sole backend")
    func noProviderResolvesSoleBackend() async throws {
        // Given
        let sut = BackendRegistry(["claude": TaggedBackend(tag: "claude")])
        
        // When
        let backend = try sut.resolve(provider: nil)
        
        // Then
        let response = try await backend.invoke(makeInv(provider: "claude"))
        
        #expect(response.text == "from:claude")
    }
    
    @Test("a model that names no provider among several backends is refused in the model's words")
    func noProviderAmongSeveralIsRefused() throws {
        // Given
        let sut = BackendRegistry([
            "claude": TaggedBackend(tag: "claude"),
            "codex": TaggedBackend(tag: "codex")
        ])
        
        // When
        let error = try #require(throws: BackendNotRegistered.self) {
            try sut.resolve(provider: nil)
        }
        
        // Then
        #expect(
            error.message
                == "a model names no provider, and 2 backends are registered (claude, codex);"
                + " name one as `<provider>[:<model>]`"
        )
    }
    
    // MARK: - Public
    // MARK: - Private
    private func makeInv(provider: String) -> AgentInvocation {
        AgentInvocation(
            id: "i",
            agent: try! Agent(model: "\(provider):x"),
            prompt: "hi"
        )
    }
}
