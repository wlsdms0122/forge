//
//  ServiceMessenger.swift
//  Forge
//
//  Created by JSilver on 12/24/26.
//

import Foundation

/// Hands a payload to a service for the run that sends it, once the service is
/// registered. A `service.send` call and a `send` step both go out here.
struct ServiceMessenger: Sendable {
    // MARK: - Property
    let serviceBus: ServiceBus
    let supervisor: ServiceSupervisor
    let workRegistry: WorkRegistry
    /// How long a service on its way is waited for.
    let patience: Duration
    
    // MARK: - Initializer
    init(
        serviceBus: ServiceBus,
        supervisor: ServiceSupervisor,
        workRegistry: WorkRegistry,
        patience: Duration = ServiceSupervisor.registrationLimit
    ) {
        self.serviceBus = serviceBus
        self.supervisor = supervisor
        self.workRegistry = workRegistry
        self.patience = patience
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
        let handle = try await handle(of: service)
        // Read after the wait, which the run may not outlive.
        let record = try await workRegistry.requireLiveRecord(runID: claims.runID, context: "service.send")
        
        return try await send(
            payload,
            to: handle,
            record: record,
            principal: claims.principal,
            isAsync: isAsync
        )
    }
    
    /// Sends for the run itself, as its own token would.
    func send(_ payload: [String: JSONValue], to service: String, runID: String) async throws -> JSONValue {
        let handle = try await handle(of: service)
        let record = try await workRegistry.liveRecord(of: runID, context: "service.send")
        
        return try await send(
            payload,
            to: handle,
            record: record,
            principal: record.principal,
            isAsync: false
        )
    }
    
    // MARK: - Private
    private func send(
        _ payload: [String: JSONValue],
        to handle: ServiceHandle,
        record: WorkRecord?,
        principal: String,
        isAsync: Bool
    ) async throws -> JSONValue {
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
    
    private func handle(of service: String) async throws -> ServiceHandle {
        let deadline = ContinuousClock.now + patience
        
        while true {
            if let handle = await serviceBus.handle(service: service) { return handle }
            
            try await supervisor.summon(service)
            
            guard ContinuousClock.now < deadline else {
                throw ServiceUnavailable("service '\(service)' did not register in time: its log may say why")
            }
            
            try await Task.sleep(for: .milliseconds(20))
        }
    }
}
