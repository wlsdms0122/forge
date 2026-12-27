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
        _ = try await messenger.workRegistry.requireLiveRecord(runID: claims.runID, context: "service.send")
        
        let service = try request.fields.requiredText("service")
        
        let payload = try request.fields.object("payload") ?? [:]
        let isAsync = try request.fields.bool("async") ?? false
        
        return try await messenger.send(payload, to: service, claims: claims, isAsync: isAsync)
    }
    
    // MARK: - Private
}
