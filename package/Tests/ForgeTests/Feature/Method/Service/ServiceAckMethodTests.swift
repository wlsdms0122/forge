//
//  ServiceAckMethodTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/24/26.
//

import Foundation
import Testing
@testable import Forge

@Suite("ServiceAckMethod Tests")
struct ServiceAckMethodTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("A service that answers with an error fails the send with its message")
    func errorFailsTheSend() async throws {
        // Given / When
        let (ack, sent) = try await Self.answer(["error": ["message": "boom"]])

        // Then
        #expect(try ack.get()["ok"]?.boolValue == true)
        let failure = #expect(throws: ServiceFailed.self) { try sent.get() }
        #expect(failure?.message == "boom")
    }

    @Test("An answer that is not an object is refused, and fails the send it answers", arguments: ["error", "result"])
    func answerThatIsNoObjectIsRefused(field: String) async throws {
        // Given / When
        let (ack, sent) = try await Self.answer([field: "boom"])

        // Then
        let refusal = #expect(throws: ProtocolError.self) { try ack.get() }
        #expect(refusal?.message == "service.ack: '\(field)' must be an object")
        #expect(throws: ServiceFailed.self) { try sent.get() }
    }

    @Test("A null field is one the service left out")
    func nullFieldIsLeftOut() async throws {
        // Given / When
        let (_, sent) = try await Self.answer(["error": .null, "result": ["v": 1]])

        // Then
        #expect(try sent.get()["v"]?.intValue == 1)
    }

    // MARK: - Private
    // What the ack and the send it answers each come to.
    private static func answer(
        _ fields: [String: JSONValue]
    ) async throws -> (ack: Result<JSONValue, any Error>, sent: Result<JSONValue, any Error>) {
        let bus = ServiceBus()
        let sut = ServiceAckMethod(serviceBus: bus)
        let service = StubService()
        let handle = await bus.register(service: "svc", schema: nil, sink: service)
        let send = Task {
            try await handle.send(
                envelope: MessageEnvelope(runID: "w", origin: .manual, rootID: nil, nodeID: nil, correlator: nil),
                payload: [:]
            )
        }
        let messageID = try await service.messageID()
        let params = fields.merging(["service": "svc", "message_id": .string(messageID)]) { field, _ in field }
        let ack: Result<JSONValue, any Error>

        do {
            ack = .success(try await sut.handle(
                RPCRequest(id: "1", method: "service.ack", params: params),
                claims: TokenClaims(principal: "service:svc")
            ))
        } catch {
            ack = .failure(error)
        }

        let limit = Task {
            try await Task.sleep(for: .seconds(3))
            send.cancel()
        }
        defer { limit.cancel() }

        return (ack, await send.result)
    }
}
