//
//  ServiceBusTests.swift
//  ForgeTests
//
//  Created by JSilver on 8/8/26.
//

import Foundation
import Testing
@testable import Forge

@Suite("ServiceBus Tests")
struct ServiceBusTests {
    private final class AckDuringEmitSink: EventSink, @unchecked Sendable {
        var handle: ServiceHandle?
        func emit(_ frame: JSONValue) async {
            let messageID = frame["message_id"]?.stringValue ?? ""
            await handle?.deliverResult(messageID: messageID, result: ["ok": true])
        }
    }
    
    private final class NoopSink: EventSink, @unchecked Sendable {
        func emit(_ frame: JSONValue) async {}
    }
    
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("A fast ack arriving during emit is not dropped")
    func fastAckDuringEmitNotDropped() async {
        // Given
        let sink = AckDuringEmitSink()
        let bus = ServiceBus()
        let handle = await bus.register(service: "svc", schema: nil, sink: sink)
        sink.handle = handle
        let env = MessageEnvelope(runID: "w", origin: .manual,
            rootID: nil, nodeID: nil, correlator: nil)
        let result: JSONValue? = await withTaskGroup(of: JSONValue?.self) { group in
            group.addTask { try? await handle.send(envelope: env, payload: [:]) }
            group.addTask { try? await Task.sleep(for: .seconds(3)); return nil }
            let first = await group.next() ?? nil
            group.cancelAll()
            
            return first
        }

        // Then
        #expect(result != nil, "A fast ack arriving during emit was dropped, hanging send (finding A)")
        #expect(result?["ok"]?.boolValue == true)
    }
    
    @Test("A late unregister does not evict the new owner's handle")
    func lateUnregisterDoesNotEvictTakeoverHandle() async {
        // Given
        let bus = ServiceBus()

        // When
        let handleA = await bus.register(service: "svc", schema: nil, sink: NoopSink())
        let handleB = await bus.register(service: "svc", schema: nil, sink: NoopSink())
        await bus.unregister(service: "svc", handle: handleA)
        let current = await bus.handle(service: "svc")

        // Then
        #expect(current != nil, "After takeover, the old EOF removed the live new handle (finding F)")
        #expect(current === handleB, "The current handle should be B")
    }
    
    @Test("A registration is removed by its own unregister")
    func ownUnregisterRemoves() async {
        // Given
        let bus = ServiceBus()

        // When
        let handle = await bus.register(service: "svc", schema: nil, sink: NoopSink())
        await bus.unregister(service: "svc", handle: handle)
        let current = await bus.handle(service: "svc")

        // Then
        #expect(current == nil, "A normal unregister should remove it")
    }

    @Test(
        "A message fails with ServiceUnavailable as the service that held it leaves or is replaced",
        arguments: [false, true]
    )
    func pendingMessageFailsAsItsServiceLeaves(isReplaced: Bool) async throws {
        // Given
        let bus = ServiceBus()
        let service = StubService()
        let successor = StubService()
        let handle = await bus.register(service: "svc", schema: nil, sink: service)
        let sent = Self.send(to: handle)
        _ = try await service.messageID()

        // When
        if isReplaced {
            _ = await bus.register(service: "svc", schema: nil, sink: successor)
        } else {
            await bus.unregister(service: "svc", handle: handle)
        }

        // Then
        let error = await #expect(throws: ServiceUnavailable.self) { try await sent.value }
        #expect(error?.message.contains("'svc'") == true)
        #expect(successor.frames == [], "the message is not sent again")
    }

    @Test("A message sent to a registration that is over fails at once", arguments: [false, true])
    func messageToAnEndedRegistrationFails(isReplaced: Bool) async throws {
        // Given
        let bus = ServiceBus()
        let service = StubService()
        let handle = await bus.register(service: "svc", schema: nil, sink: service)

        if isReplaced {
            _ = await bus.register(service: "svc", schema: nil, sink: NoopSink())
        } else {
            await bus.unregister(service: "svc", handle: handle)
        }

        // When
        let sent = Self.send(to: handle)

        // Then
        await #expect(throws: ServiceUnavailable.self) { try await sent.value }
        #expect(service.frames == [])
    }

    // MARK: - Private
    // A send that is cancelled where nothing else ends it.
    private static func send(to handle: ServiceHandle) -> Task<JSONValue, any Error> {
        let send = Task {
            try await handle.send(
                envelope: MessageEnvelope(runID: "w", origin: .manual, rootID: nil, nodeID: nil, correlator: nil),
                payload: [:]
            )
        }

        Task {
            try? await Task.sleep(for: .seconds(10))
            send.cancel()
        }

        return send
    }
}
