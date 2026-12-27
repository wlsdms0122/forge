//
//  ConnectionHandlerTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/24/26.
//

import Darwin
import Foundation
import Testing
@testable import Forge

@Suite("ConnectionHandler Tests")
struct ConnectionHandlerTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("A connection that closes while its service.send waits cancels the message once, after it")
    func closedConnectionCancelsItsMessage() async throws {
        // Given
        var descriptors: [Int32] = [0, 0]
        try #require(socketpair(AF_UNIX, SOCK_STREAM, 0, &descriptors) == 0)
        let peer = descriptors[1]
        let bus = ServiceBus()
        let service = StubService()
        _ = await bus.register(service: "svc", schema: nil, sink: service)
        let authority = TokenAuthority()
        let send = ServiceSendMethod(messenger: ServiceMessenger(serviceBus: bus, workRegistry: WorkRegistry()))
        let sut = ConnectionHandler(
            connection: Connection(fd: descriptors[0]),
            router: RPCRouter(
                methods: [
                    RPCMethod("service.send", .unary(.token) { request, claims in
                        try await send.handle(request, claims: claims)
                    })
                ],
                authority: authority
            )
        )
        let running = Task { await sut.run() }
        let token = authority.mint(TokenClaims(principal: "system:admin"))
        let line = #"{"id":"1","method":"service.send","params":{"token":"\#(token)","service":"svc","payload":{}}}"#
        try FileHandle(fileDescriptor: peer, closeOnDealloc: false).write(contentsOf: Data((line + "\n").utf8))
        let messageID = try await service.messageID()

        // When
        Darwin.close(peer)
        await running.value

        // Then
        #expect(try await service.messageID(1) == messageID)
        try await Task.sleep(for: .milliseconds(100))
        #expect(service.kinds == ["service.message", "service.message_cancelled"])
    }

    @Test("A peer that ended its own side alone is given its answer")
    func halfClosedPeerIsAnswered() async throws {
        // Given
        var descriptors: [Int32] = [0, 0]
        try #require(socketpair(AF_UNIX, SOCK_STREAM, 0, &descriptors) == 0)
        let peer = descriptors[1]
        let bus = ServiceBus()
        let service = StubService()
        _ = await bus.register(service: "svc", schema: nil, sink: service)
        let authority = TokenAuthority()
        let send = ServiceSendMethod(messenger: ServiceMessenger(serviceBus: bus, workRegistry: WorkRegistry()))
        let sut = ConnectionHandler(
            connection: Connection(fd: descriptors[0]),
            router: RPCRouter(
                methods: [
                    RPCMethod("service.send", .unary(.token) { request, claims in
                        try await send.handle(request, claims: claims)
                    })
                ],
                authority: authority
            )
        )
        let running = Task { await sut.run() }
        let token = authority.mint(TokenClaims(principal: "system:admin"))
        let line = #"{"id":"1","method":"service.send","params":{"token":"\#(token)","service":"svc","payload":{}}}"#
        try FileHandle(fileDescriptor: peer, closeOnDealloc: false).write(contentsOf: Data((line + "\n").utf8))
        let messageID = try await service.messageID()

        // When
        shutdown(peer, SHUT_WR)
        try await Task.sleep(for: .milliseconds(100))
        await bus.deliverResult(service: "svc", messageID: messageID, result: ["said": "it"])
        
        await running.value
        
        // Then
        let answer = try FileHandle(fileDescriptor: peer, closeOnDealloc: true).readToEnd() ?? Data()
        
        #expect(String(decoding: answer, as: UTF8.self).contains(#""said":"it""#))
        #expect(service.kinds == ["service.message"])
    }
    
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
