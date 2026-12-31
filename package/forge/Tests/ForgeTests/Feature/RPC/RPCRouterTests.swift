//
//  RPCRouterTests.swift
//  ForgeTests
//
//  Created by JSilver on 10/25/26.
//

import Foundation
import Testing
@testable import Forge

@Suite("RPCRouter Tests")
struct RPCRouterTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("A request without a token is refused where it is not the owner's", arguments: [[:], ["token": .null]] as [[String: JSONValue]])
    func tokenRequiredOfOthers(params: [String: JSONValue]) async throws {
        // Given
        let sut = Self.router(TokenAuthority())

        // When
        let error = await #expect(throws: ProtocolError.self) {
            _ = try await sut.dispatch(Self.request("test.operator", params), isOwner: false)
        }

        // Then
        #expect(error?.message.contains("'token' required") == true)
    }

    @Test("A request of the owner's without a token is the administrator's", arguments: [[:], ["token": .null]] as [[String: JSONValue]])
    func ownerNeedsNoToken(params: [String: JSONValue]) async throws {
        // Given
        let sut = RPCRouter(
            methods: [RPCMethod("test.who", .unary(.operator) { _, claims in .string(claims.principal) })],
            authority: TokenAuthority()
        )

        // When
        let principal = try await sut.dispatch(Self.request("test.who", params), isOwner: true)

        // Then
        #expect(principal == "system:admin")
    }

    @Test("An empty token and one that is no text are refused, the owner's too", arguments: ["", 7, true, [:]] as [JSONValue])
    func tokenThatIsNoneIsRefused(token: JSONValue) async throws {
        // Given
        let sut = Self.router(TokenAuthority())

        // When / Then
        await #expect(throws: ProtocolError.self) {
            _ = try await sut.dispatch(Self.request("test.operator", ["token": token]), isOwner: true)
        }
    }

    @Test("The owner is who their token says while they hand one")
    func tokenIsHeededOfTheOwner() async throws {
        // Given
        let authority = TokenAuthority()
        let sut = Self.router(authority)
        let run = authority.mint(TokenClaims(principal: "cli:response", runID: "wf-1"))

        // When / Then
        await #expect(throws: ProtocolError.self) {
            _ = try await sut.dispatch(Self.operatorCall(token: run), isOwner: true)
        }
        await #expect(throws: TokenRejected.self) {
            _ = try await sut.dispatch(Self.operatorCall(token: "stale"), isOwner: true)
        }
    }

    @Test("A token another daemon minted is rejected")
    func foreignTokenRejected() async throws {
        // Given
        let authority = TokenAuthority()
        let sut = RPCRouter(methods: TokenNamespace(authority: authority).methods, authority: authority)
        let foreign = TokenAuthority().mint(TokenClaims(principal: "system:admin"))

        // When / Then
        await #expect(throws: TokenRejected.self) {
            _ = try await sut.dispatch(
                Self.request("token.issue", ["token": .string(foreign), "principal": "system:runner"]),
                isOwner: false
            )
        }
    }

    @Test("A run's token cannot call an operator method")
    func operatorRefusesRunToken() async throws {
        // Given
        let authority = TokenAuthority()
        let sut = Self.router(authority)
        let run = authority.mint(TokenClaims(principal: "cli:response", runID: "wf-1"))

        // When
        let error = await #expect(throws: ProtocolError.self) {
            _ = try await sut.dispatch(Self.operatorCall(token: run), isOwner: false)
        }

        // Then
        #expect(error?.message.contains("operator action") == true)
    }

    @Test("An operator token calls an operator method")
    func operatorAcceptsOperatorToken() async throws {
        // Given
        let authority = TokenAuthority()
        let sut = Self.router(authority)

        for principal in ["system:admin", "system:runner", "admin:jineun"] {
            let token = authority.mint(TokenClaims(principal: principal))

            // When
            let result = try await sut.dispatch(Self.operatorCall(token: token), isOwner: false)

            // Then
            #expect(result["ok"]?.boolValue == true, "\(principal) should pass the gate")
        }
    }

    @Test("An open method answers without a token")
    func openNeedsNoToken() async throws {
        // Given
        let sut = RPCRouter(
            methods: [RPCMethod("daemon.ping", .open { _ in ["pong": true] })],
            authority: TokenAuthority()
        )

        // When
        let result = try await sut.dispatch(Self.request("daemon.ping", [:]), isOwner: false)

        // Then
        #expect(result["pong"]?.boolValue == true)
    }

    // MARK: - Public
    // MARK: - Private
    private static func router(_ authority: TokenAuthority) -> RPCRouter {
        RPCRouter(
            methods: [RPCMethod("test.operator", .unary(.operator) { _, _ in ["ok": true] })],
            authority: authority
        )
    }

    private static func operatorCall(token: String) -> RPCRequest {
        request("test.operator", ["token": .string(token)])
    }

    private static func request(_ method: String, _ params: [String: JSONValue]) -> RPCRequest {
        RPCRequest(id: "1", method: method, params: params)
    }
}
