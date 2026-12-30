//
//  ServiceMessenger.swift
//  Forge
//
//  Created by JSilver on 12/24/26.
//

import Foundation

/// Hands a payload to a registered service for the run that sends it. A
/// `service.send` call and a `send` step both go out here.
struct ServiceMessenger: Sendable {
    // MARK: - Property
    let serviceBus: ServiceBus
    let workRegistry: WorkRegistry
    
    // MARK: - Initializer
    init(serviceBus: ServiceBus, workRegistry: WorkRegistry) {
        self.serviceBus = serviceBus
        self.workRegistry = workRegistry
    }
    
    // MARK: - Public
    /// Sends for whoever holds the token. Without a run the sender is an
    /// operator, and the envelope names no run.
    func send(
        _ payload: [String: JSONValue],
        to service: String,
        claims: TokenClaims,
        isAsync: Bool
    ) async throws -> JSONValue {
        let record = try await workRegistry.requireLiveRecord(runID: claims.runID, context: "service.send")
        
        return try await send(
            payload,
            to: service,
            record: record,
            principal: claims.principal,
            isAsync: isAsync
        )
    }
    
    /// Sends for the run itself, as its own token would.
    func send(_ payload: [String: JSONValue], to service: String, runID: String) async throws -> JSONValue {
        let record = try await workRegistry.liveRecord(of: runID, context: "service.send")
        
        return try await send(
            payload,
            to: service,
            record: record,
            principal: record.principal,
            isAsync: false
        )
    }
    
    // MARK: - Private
    private func send(
        _ payload: [String: JSONValue],
        to service: String,
        record: WorkRecord?,
        principal: String,
        isAsync: Bool
    ) async throws -> JSONValue {
        guard let handle = await serviceBus.handle(service: service) else {
            throw ServiceUnavailable("no service '\(service)' is registered")
        }
        
        let envelope = MessageEnvelope(
            runID: record?.runID ?? "",
            origin: record?.origin ?? .rpc,
            rootID: record?.rootID,
            nodeID: record?.nodeID,
            correlator: record?.correlator,
            principal: principal
        )
        
        return try await handle.send(envelope: envelope, payload: .object(payload), isAsync: isAsync)
    }
}
