//
//  ServiceSendMethod.swift
//  Forge
//
//  Created by JSilver on 8/9/26.
//

import Foundation

struct ServiceSendMethod: Sendable {
    // MARK: - Property
    let messenger: ServiceMessenger
    
    // MARK: - Initializer
    init(messenger: ServiceMessenger) {
        self.messenger = messenger
    }
    
    // MARK: - Public
    func handle(_ request: RPCRequest, claims: TokenClaims) async throws -> JSONValue {
        guard let service = request.params["service"]?.stringValue, !service.isEmpty else {
            throw ProtocolError("service.send: 'service' (string) required")
        }
        
        let payload = request.params["payload"]?.objectValue ?? [:]
        let isAsync = request.params["async"]?.boolValue ?? false
        
        return try await messenger.send(payload, to: service, runID: claims.runID, isAsync: isAsync)
    }
    
    // MARK: - Private
}
