//
//  ProviderStatusMethodTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/31/26.
//

@testable import Forge
import Foundation
import Testing

@Suite("ProviderStatusMethod Tests")
struct ProviderStatusMethodTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("provider.status always includes installation, login, and quota with unsupported state when unimplemented")
    func returnsProvidersWithExplicitUnsupportedStates() async throws {
        // Given
        let endpoint = try #require(URL(string: "http://localhost:11434/v1"))
        let store = ProviderStatusStore(
            providers: [
                ProviderConfig(name: "local", backend: .openAICompatible(endpoint: endpoint, apiKey: nil))
            ],
            backends: BackendRegistry(["local": StubBackend()])
        )
        let sut = ProviderStatusMethod(store: store)
        
        // When
        let result = try await sut.handle(RPCRequest(id: "1", method: "provider.status", params: [:]))
        
        // Then
        #expect(result == [
            "providers": [
                [
                    "name": "local",
                    "kind": "openai-compat",
                    "installation": ["state": "unsupported"],
                    "login": ["state": "unsupported"],
                    "quota": ["state": "unsupported"]
                ]
            ]
        ])
    }
    
    @Test("provider.status validates name type, emptiness, and registration")
    func validatesNameParameter() async throws {
        // Given
        let endpoint = try #require(URL(string: "http://localhost:11434/v1"))
        let store = ProviderStatusStore(
            providers: [
                ProviderConfig(name: "local", backend: .openAICompatible(endpoint: endpoint, apiKey: nil))
            ],
            backends: BackendRegistry(["local": StubBackend()])
        )
        let sut = ProviderStatusMethod(store: store)
        
        // When, Then
        await #expect(throws: ProtocolError.self) {
            _ = try await sut.handle(RPCRequest(id: "1", method: "provider.status", params: ["name": .int(1)]))
        }
        await #expect(throws: ProtocolError.self) {
            _ = try await sut.handle(RPCRequest(id: "2", method: "provider.status", params: ["name": .string("")]))
        }
        await #expect(throws: BackendNotRegistered.self) {
            _ = try await sut.handle(RPCRequest(id: "3", method: "provider.status", params: ["name": .string("missing")]))
        }
        let filtered = try await sut.handle(
            RPCRequest(id: "4", method: "provider.status", params: ["name": .string("local")])
        )
        #expect(filtered == [
            "providers": [
                [
                    "name": "local",
                    "kind": "openai-compat",
                    "installation": ["state": "unsupported"],
                    "login": ["state": "unsupported"],
                    "quota": ["state": "unsupported"]
                ]
            ]
        ])
    }
    
    @Test("provider.status requires token for non-owners and admits run tokens")
    func enforcesTokenAccess() async throws {
        // Given
        let endpoint = try #require(URL(string: "http://localhost:11434/v1"))
        let store = ProviderStatusStore(
            providers: [
                ProviderConfig(name: "local", backend: .openAICompatible(endpoint: endpoint, apiKey: nil))
            ],
            backends: BackendRegistry(["local": StubBackend()])
        )
        let authority = TokenAuthority()
        let router = RPCRouter(methods: ProviderNamespace(store: store).methods, authority: authority)
        let runToken = authority.mint(TokenClaims(principal: "cli:check.yaml", runID: "r1"))
        
        // When, Then
        await #expect(throws: ProtocolError.self) {
            _ = try await router.dispatch(
                RPCRequest(id: "1", method: "provider.status", params: [:]),
                isOwner: false
            )
        }
        let withToken = try await router.dispatch(
            RPCRequest(id: "2", method: "provider.status", params: ["token": .string(runToken)]),
            isOwner: false
        )
        #expect(withToken == [
            "providers": [
                [
                    "name": "local",
                    "kind": "openai-compat",
                    "installation": ["state": "unsupported"],
                    "login": ["state": "unsupported"],
                    "quota": ["state": "unsupported"]
                ]
            ]
        ])
    }
    
    // MARK: - Public
    // MARK: - Private
}
