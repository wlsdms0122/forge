//
//  ServedConnection.swift
//  ForgeTests
//
//  Created by JSilver on 12/24/26.
//

import Foundation
import Darwin
@testable import Forge

// The client's end of a connection the daemon's handler serves.
final class ServedConnection: @unchecked Sendable {
    enum Reading: Equatable {
        case line(JSONValue)
        // The daemon closed the connection.
        case ended
        case nothing
    }

    // MARK: - Property
    private let descriptor: Int32
    private var buffer = Data()

    // MARK: - Initializer
    init(router: RPCRouter) {
        var descriptors: [Int32] = [0, 0]
        precondition(socketpair(AF_UNIX, SOCK_STREAM, 0, &descriptors) == 0)

        for descriptor in descriptors {
            var on: Int32 = 1
            setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        }

        self.descriptor = descriptors[1]

        let handler = ConnectionHandler(connection: Connection(fd: descriptors[0]), router: router)
        Task { await handler.run() }
    }

    deinit {
        Darwin.close(descriptor)
    }

    // MARK: - Public
    func send(_ line: String) {
        let bytes = Array((line + "\n").utf8)
        _ = write(descriptor, bytes, bytes.count)
    }

    func read(within limit: Duration = .seconds(20)) async throws -> Reading {
        let deadline = ContinuousClock.now + limit

        while true {
            if let end = buffer.firstIndex(of: 0x0a) {
                let line = Data(buffer[buffer.startIndex..<end])
                buffer = Data(buffer[buffer.index(after: end)...])

                return .line(try JSONDecoder().decode(JSONValue.self, from: line))
            }

            var chunk = [UInt8](repeating: 0, count: 4096)
            let count = recv(descriptor, &chunk, chunk.count, MSG_DONTWAIT)

            if count == 0 { return .ended }

            if count > 0 {
                buffer.append(contentsOf: chunk[0..<count])
            } else if ContinuousClock.now >= deadline {
                return .nothing
            } else {
                try await Task.sleep(for: .milliseconds(10))
            }
        }
    }

    // MARK: - Private
}
