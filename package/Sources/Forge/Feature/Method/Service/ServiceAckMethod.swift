//
//  ServiceAckMethod.swift
//  Forge
//
//  Created by JSilver on 8/9/26.
//

import Foundation

struct ServiceAckMethod: Sendable {
    // MARK: - Property
    let serviceBus: ServiceBus

    // MARK: - Initializer
    init(serviceBus: ServiceBus) {
        self.serviceBus = serviceBus
    }

    // MARK: - Public
    func handle(_ request: RPCRequest, claims: TokenClaims) async throws -> JSONValue {
        guard let service = request.params["service"]?.stringValue, !service.isEmpty else {
            throw ProtocolError("service.ack: 'service' required")
        }

        try ServiceAuthorization.requireActingAs(
            service,
            claims: claims,
            method: "service.ack"
        )

        guard let messageID = request.params["message_id"]?.stringValue, !messageID.isEmpty else {
            throw ProtocolError("service.ack: 'message_id' required")
        }

        if let error = try await answer("error", in: request, service: service, messageID: messageID) {
            await serviceBus.deliverError(
                service: service,
                messageID: messageID,
                message: error["message"]?.stringValue ?? "service error"
            )
        } else {
            let result = try await answer("result", in: request, service: service, messageID: messageID) ?? [:]
            await serviceBus.deliverResult(
                service: service,
                messageID: messageID,
                result: .object(result)
            )
        }

        return ["ok": true]
    }

    // MARK: - Private
    // The object the service answered with under the field, nil where it left
    // the field out. Anything else there is refused, and fails the send it
    // answers, which no other answer is coming for.
    private func answer(
        _ field: String,
        in request: RPCRequest,
        service: String,
        messageID: String
    ) async throws -> [String: JSONValue]? {
        guard let value = request.params[field], value != .null else { return nil }

        guard let object = value.objectValue else {
            await serviceBus.deliverError(
                service: service,
                messageID: messageID,
                message: "service '\(service)' answered with '\(field)' that is not an object"
            )

            throw ProtocolError("service.ack: '\(field)' must be an object")
        }

        return object
    }
}
