//
//  ResourceReadMethod.swift
//  Forge
//
//  Created by JSilver on 8/9/26.
//

import Foundation

struct ResourceReadMethod: Sendable {
    // MARK: - Property
    let workingDirectory: WorkingDirectory
    let defaultMaxBytes: Int

    // MARK: - Initializer
    init(
        workingDirectory: WorkingDirectory,
        defaultMaxBytes: Int = 64 * 1024
    ) {
        self.workingDirectory = workingDirectory
        self.defaultMaxBytes = defaultMaxBytes
    }

    // MARK: - Public
    func handle(_ request: RPCRequest) async throws -> JSONValue {
        guard let path = request.params["path"]?.stringValue else {
            throw ProtocolError("resource.read: 'path' (string) required")
        }

        let cap: Int

        if let field = request.params["maximum_bytes"] {
            guard let maximumBytes = field.intValue, maximumBytes > 0 else {
                throw ProtocolError("resource.read: 'maximum_bytes' must be a positive integer")
            }

            cap = maximumBytes
        } else {
            cap = defaultMaxBytes
        }

        let body = try await workingDirectory.readInside(path)
        var room = cap
        let shown = body.prefix { character in
            room -= character.utf8.count

            return room >= 0
        }

        return [
            "path": .string(path),
            "body": .string(String(shown)),
            "size": .int(body.utf8.count),
            "truncated": .bool(shown.endIndex < body.endIndex)
        ]
    }

    // MARK: - Private
}
