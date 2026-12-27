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
        guard let service = try? request.fields.text("service") else {
            throw ProtocolError("service.ack: 'service' required")
        }

        try ServiceAuthorization.requireActingAs(
            service,
            claims: claims,
            method: "service.ack"
        )

        guard let messageID = try? request.fields.text("message_id") else {
            throw ProtocolError("service.ack: 'message_id' required")
        }

        do {
            switch try Self.answer(in: request.fields) {
            case let .success(result):
                await serviceBus.deliverResult(service: service, messageID: messageID, result: .object(result))
            case let .failure(failure):
                await serviceBus.deliverError(service: service, messageID: messageID, message: failure.message)
            }
        } catch let refusal as ProtocolError {
            // No other answer to the message is coming.
            await serviceBus.deliverError(
                service: service,
                messageID: messageID,
                message: "service '\(service)' answered with what is no answer: \(refusal.message)"
            )
            
            throw refusal
        }
        
        return ["ok": true]
    }
    
    // MARK: - Private
    private static func answer(in fields: RPCObject) throws -> Result<[String: JSONValue], ServiceFailed> {
        let result = try fields.object("result")
        
        guard let error = try fields.object("error") else { return .success(result ?? [:]) }
        guard result == nil else {
            throw ProtocolError("service.ack: 'result' and 'error' exclude each other")
        }
        guard let message = error["message"]?.stringValue else {
            throw ProtocolError("service.ack: 'error' needs a 'message' (string)")
        }
        
        return .failure(ServiceFailed(message))
    }
}
