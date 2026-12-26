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
    /// Without a run the sender is an operator, and the envelope names no run.
    func send(
        _ payload: [String: JSONValue],
        to service: String,
        runID: String?,
        isAsync: Bool = false
    ) async throws -> JSONValue {
        let record = try await workRegistry.requireLiveRecord(runID: runID, context: "service.send")
        
        guard let handle = await serviceBus.handle(service: service) else {
            throw ServiceUnavailable("no service '\(service)' is registered")
        }
        
        let envelope = MessageEnvelope(
            runID: record?.runID ?? "",
            origin: record?.origin ?? .rpc,
            rootID: record?.rootID,
            nodeID: record?.nodeID,
            correlator: record?.correlator
        )
        
        return try await handle.send(envelope: envelope, payload: .object(payload), isAsync: isAsync)
    }
    
    // MARK: - Private
}
