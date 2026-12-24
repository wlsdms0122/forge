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
    
    // A service whose message stays on its way until it is let through. It runs
    // on the executor of the handle that sends to it, so a frame the handle
    // sends is in before the handle's next job.
    private actor HeldService: EventSink {
        nonisolated let departures: AsyncStream<JSONValue>
        nonisolated(unsafe) var handle: ServiceHandle!

        private(set) var frames: [JSONValue] = []

        private let departed: AsyncStream<JSONValue>.Continuation
        private var held: CheckedContinuation<Void, Never>?

        nonisolated var unownedExecutor: UnownedSerialExecutor { handle.unownedExecutor }

        init() {
            (departures, departed) = AsyncStream.makeStream()
        }

        func emit(_ frame: JSONValue) async {
            if frame["kind"] == "service.message" {
                await withCheckedContinuation { continuation in
                    held = continuation
                    departed.yield(frame)
                }
            } else {
                departed.yield(frame)
            }

            frames.append(frame)
        }

        func letThrough() {
            held?.resume()
            held = nil
        }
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

    @Test("A message whose sender stops waiting is cancelled once, after it arrived", .timeLimit(.minutes(1)))
    func cancelledSenderCancelsItsMessage() async throws {
        // Given
        let service = HeldService()
        let handle = ServiceHandle(service: "svc", schema: nil, sink: service)
        service.handle = handle
        var departures = service.departures.makeAsyncIterator()
        let sent = Self.send(to: handle)
        let message = try #require(await departures.next())

        // When
        sent.cancel()
        await #expect(throws: CancellationError.self) { try await sent.value }
        await service.letThrough()
        _ = await departures.next()

        // Then
        #expect(await service.frames == [
            message,
            [
                "kind": "service.message_cancelled",
                "service": "svc",
                "message_id": try #require(message["message_id"])
            ]
        ])
    }

    @Test("An answer after the cancellation is taken and dropped, and the next message is answered")
    func lateAnswerIsDropped() async throws {
        // Given
        let bus = ServiceBus()
        let service = StubService()
        let handle = await bus.register(service: "svc", schema: nil, sink: service)
        let ack = ServiceAckMethod(serviceBus: bus)
        let claims = TokenClaims(principal: "service:svc")
        let sent = Self.send(to: handle)
        let messageID = try await service.messageID()
        sent.cancel()
        _ = try await service.frame(1)

        // When
        let taken = try await ack.handle(Self.answer(messageID, ["late": true]), claims: claims)

        // Then
        let next = Self.send(to: handle)
        _ = try await ack.handle(Self.answer(try await service.messageID(2), ["late": false]), claims: claims)
        #expect(taken == ["ok": true])
        #expect(try await next.value == ["late": false])
        #expect(service.kinds == ["service.message", "service.message_cancelled", "service.message"])
    }

    @Test("A message that was answered is not cancelled")
    func answeredMessageIsNotCancelled() async throws {
        // Given
        let bus = ServiceBus()
        let service = StubService()
        let handle = await bus.register(service: "svc", schema: nil, sink: service)
        let sent = Self.send(to: handle)

        // When
        await bus.deliverResult(service: "svc", messageID: try await service.messageID(), result: ["ok": true])
        _ = try await sent.value
        sent.cancel()

        // Then
        try await Task.sleep(for: .milliseconds(100))
        #expect(service.kinds == ["service.message"])
    }

    @Test("A message sent with async is not cancelled")
    func asyncMessageIsNotCancelled() async throws {
        // Given
        let bus = ServiceBus()
        let service = StubService(messageDelay: .milliseconds(50))
        let handle = await bus.register(service: "svc", schema: nil, sink: service)
        let sent = Self.send(to: handle, isAsync: true)

        // When
        try await service.departure()
        sent.cancel()

        // Then
        _ = try await sent.value
        try await Task.sleep(for: .milliseconds(100))
        #expect(service.kinds == ["service.message"])
    }

    @Test("A service that left is not told of a cancellation")
    func serviceThatLeftIsNotTold() async throws {
        // Given
        let bus = ServiceBus()
        let service = StubService(messageDelay: .seconds(60))
        let handle = await bus.register(service: "svc", schema: nil, sink: service)
        let sent = Self.send(to: handle)
        try await service.departure()

        // When
        sent.cancel()
        await #expect(throws: CancellationError.self) { try await sent.value }
        await bus.unregister(service: "svc", handle: handle)
        service.arrive()

        // Then
        _ = try await service.frame(0)
        try await Task.sleep(for: .milliseconds(100))
        #expect(service.kinds == ["service.message"])
    }

    // MARK: - Private
    private static func answer(_ messageID: String, _ result: JSONValue) -> RPCRequest {
        RPCRequest(
            id: "a",
            method: "service.ack",
            params: ["service": "svc", "message_id": .string(messageID), "result": result]
        )
    }

    // A send that is cancelled where nothing else ends it.
    private static func send(to handle: ServiceHandle, isAsync: Bool = false) -> Task<JSONValue, any Error> {
        let send = Task {
            try await handle.send(
                envelope: MessageEnvelope(runID: "w", origin: .manual, rootID: nil, nodeID: nil, correlator: nil),
                payload: [:],
                isAsync: isAsync
            )
        }

        Task {
            try? await Task.sleep(for: .seconds(10))
            send.cancel()
        }

        return send
    }
}
