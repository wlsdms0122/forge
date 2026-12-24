//
//  ResourceReadMethodTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/24/26.
//

import Foundation
import Testing
@testable import Forge

@Suite("ResourceReadMethod Tests")
struct ResourceReadMethodTests {
    // MARK: - Property
    private let temporary = TemporaryDirectory("resourceread")

    // MARK: - Initializer
    // MARK: - Test
    @Test("A body past maximum_bytes is cut there and marked")
    func bodyIsCutAtTheCap() async throws {
        // Given
        let sut = try makeMethod(holding: "abcdef")

        // When
        let result = try await sut.handle(Self.request(maximumBytes: 3))

        // Then
        #expect(result["body"]?.stringValue == "abc\n... (truncated)")
        #expect(result["size"]?.intValue == 6)
        #expect(result["truncated"]?.boolValue == true)
    }

    @Test("A maximum_bytes that is no positive integer is refused", arguments: [0, -1, "3"] as [JSONValue])
    func capThatCapsNothingIsRefused(maximumBytes: JSONValue) async throws {
        // Given
        let sut = try makeMethod(holding: "abcdef")

        // When
        let refusal = await #expect(throws: ProtocolError.self) {
            _ = try await sut.handle(Self.request(maximumBytes: maximumBytes))
        }

        // Then
        #expect(refusal?.message == "resource.read: 'maximum_bytes' must be a positive integer")
    }

    // MARK: - Private
    private static func request(maximumBytes: JSONValue) -> RPCRequest {
        RPCRequest(id: "1", method: "resource.read", params: ["path": "a.md", "maximum_bytes": maximumBytes])
    }

    private func makeMethod(holding text: String) throws -> ResourceReadMethod {
        try temporary.write(text, to: "a.md")

        return ResourceReadMethod(workingDirectory: WorkingDirectory(directory: temporary.url))
    }
}
