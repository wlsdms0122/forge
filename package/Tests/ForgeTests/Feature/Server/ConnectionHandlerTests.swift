//
//  ConnectionHandlerTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/24/26.
//

import Foundation
import Testing
@testable import Forge

@Suite("ConnectionHandler Tests")
struct ConnectionHandlerTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test(
        "A line that is no request is answered with a ProtocolError, under its id where it has one",
        arguments: [
            (#"{"id":"1","params":{}}"#, JSONValue.string("1")),
            (#"{"id":1,"method":"daemon.ping"}"#, JSONValue.null),
            (#"{"method":"daemon.ping"}"#, JSONValue.null),
            ("[]", JSONValue.null),
            ("not json", JSONValue.null)
        ]
    )
    func malformedLineIsAnswered(line: String, id: JSONValue) async throws {
        // Given
        let sut = ServedConnection(router: Self.router())

        // When
        sut.send(line)

        // Then
        guard case let .line(answer) = try await sut.read() else {
            Issue.record("no answer to \(line)")

            return
        }
        #expect(answer["id"] == id)
        #expect(answer["error"]?["type"]?.stringValue == "ProtocolError")
    }

    @Test("A connection a malformed line came in on still answers the next request")
    func connectionOutlivesAMalformedLine() async throws {
        // Given
        let sut = ServedConnection(router: Self.router())
        sut.send("not json")
        _ = try await sut.read(within: .milliseconds(500))

        // When
        sut.send(#"{"id":"2","method":"daemon.ping"}"#)

        // Then
        #expect(try await sut.read() == .line(["id": "2", "result": ["pong": true]]))
    }

    // MARK: - Private
    private static func router() -> RPCRouter {
        RPCRouter(
            methods: [RPCMethod("daemon.ping", .open { _ in ["pong": true] })],
            authority: TokenAuthority()
        )
    }
}
