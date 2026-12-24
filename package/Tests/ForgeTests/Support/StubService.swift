//
//  StubService.swift
//  ForgeTests
//
//  Created by JSilver on 12/24/26.
//

import Foundation
@testable import Forge

// The connection of a registered service, holding the frames sent to it in the
// order they arrived.
final class StubService: EventSink {
    struct FrameMissing: Error {}

    // MARK: - Property
    // How long a message is on its way before it arrives, unless `arrive` ends it.
    let messageDelay: Duration

    private let arrived = OrderedCollector<JSONValue>()
    private let departed = OrderedCollector<JSONValue>()
    private let hurried = OrderedCollector<Bool>()

    var frames: [JSONValue] { arrived.elements }

    var kinds: [String] { frames.compactMap { frame in frame["kind"]?.stringValue } }

    // MARK: - Initializer
    init(messageDelay: Duration = .zero) {
        self.messageDelay = messageDelay
    }

    // MARK: - Lifecycle
    func emit(_ frame: JSONValue) async {
        departed.append(frame)

        if frame["kind"] == "service.message" {
            let arrival = ContinuousClock.now + messageDelay

            while ContinuousClock.now < arrival, hurried.elements.isEmpty {
                try? await Task.sleep(for: .milliseconds(5))
            }
        }

        arrived.append(frame)
    }

    // MARK: - Public
    // The frame at a position, once it arrives.
    func frame(_ position: Int) async throws -> JSONValue {
        try await Self.element(position, of: arrived)
    }

    // Returns once the first frame is on its way.
    func departure() async throws {
        _ = try await Self.element(0, of: departed)
    }

    // Ends the way of the messages, whatever is left of it.
    func arrive() {
        hurried.append(true)
    }

    // The id of the message at a position, once it arrives.
    func messageID(_ position: Int = 0) async throws -> String {
        guard let messageID = try await frame(position)["message_id"]?.stringValue else { throw FrameMissing() }

        return messageID
    }

    // MARK: - Private
    private static func element(
        _ position: Int,
        of frames: OrderedCollector<JSONValue>
    ) async throws -> JSONValue {
        let deadline = ContinuousClock.now + .seconds(10)

        while ContinuousClock.now < deadline {
            let elements = frames.elements

            if elements.count > position { return elements[position] }

            try await Task.sleep(for: .milliseconds(5))
        }

        throw FrameMissing()
    }
}
