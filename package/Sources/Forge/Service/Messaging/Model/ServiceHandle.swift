//
//  ServiceHandle.swift
//  Forge
//
//  Created by JSilver on 8/9/26.
//

import Foundation

actor ServiceHandle {
    /// A message whose sender waits for the answer, and the task that hands it
    /// to the service.
    private struct Pending {
        // MARK: - Property
        let continuation: CheckedContinuation<JSONValue, any Error>
        let delivery: Task<Void, Never>
        
        // MARK: - Initializer
        // MARK: - Public
        // MARK: - Private
    }
    
    // MARK: - Property
    let service: String
    let schema: JSONValue?
    
    private let sink: any EventSink
    // The answer to the registration, which comes before every message.
    private let acknowledging: Task<Void, Never>
    
    private var pending: [String: Pending] = [:]
    private var isClosed = false
    
    private var left: ServiceUnavailable {
        ServiceUnavailable("service '\(service)' left without answering")
    }
    
    // MARK: - Initializer
    init(
        service: String,
        schema: JSONValue?,
        sink: any EventSink,
        acknowledgement: JSONValue? = nil
    ) {
        self.service = service
        self.schema = schema
        self.sink = sink
        self.acknowledging = Task {
            if let acknowledgement { await sink.emit(acknowledgement) }
        }
    }
    
    // MARK: - Public
    func send(
        envelope: MessageEnvelope,
        payload: JSONValue,
        isAsync: Bool = false
    ) async throws -> JSONValue {
        guard !isClosed else { throw left }
        
        let messageID = "m-\(UUID().uuidString.prefix(12))"
        
        var envelopeObject: [String: JSONValue] = [
            "run_id": .string(envelope.runID),
            "origin": envelope.origin.jsonValue,
            "principal": .string(envelope.principal)
        ]
        
        if let rootID = envelope.rootID { envelopeObject["root_id"] = .string(rootID) }
        if let nodeID = envelope.nodeID { envelopeObject["id"] = .string(nodeID) }
        if let correlator = envelope.correlator { envelopeObject["correlator"] = .string(correlator) }
        
        let frame: JSONValue = [
            "kind": "service.message",
            "service": .string(service),
            "message_id": .string(messageID),
            "envelope": .object(envelopeObject),
            "payload": payload
        ]
        
        if isAsync {
            await acknowledging.value
            await sink.emit(frame)
            
            return [
                "service": .string(service),
                "message_id": .string(messageID),
                "status": "dispatched"
            ]
        }
        
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation {
                (continuation: CheckedContinuation<JSONValue, any Error>) in
                if Task.isCancelled {
                    continuation.resume(throwing: CancellationError())
                    
                    return
                }
                
                pending[messageID] = Pending(
                    continuation: continuation,
                    delivery: Task {
                        await acknowledging.value
                        await sink.emit(frame)
                    }
                )
            }
        } onCancel: {
            Task { [self] in await self.cancelPending(messageID: messageID) }
        }
    }
    
    func deliverResult(messageID: String, result: JSONValue) {
        guard let message = pending.removeValue(forKey: messageID) else { return }
        
        message.continuation.resume(returning: result)
    }
    
    func deliverError(messageID: String, message: String) {
        guard let sent = pending.removeValue(forKey: messageID) else { return }
        
        sent.continuation.resume(throwing: ServiceFailed(message))
    }
    
    /// Ends the registration: nothing it still owes an answer waits on, nothing
    /// is sent to it again, and the service behind it is told.
    func close() async {
        isClosed = true
        
        for (_, message) in pending {
            message.continuation.resume(throwing: left)
        }
        
        pending.removeAll()
        
        await sink.close()
    }
    
    // MARK: - Private
    /// The sender stopped waiting. The service is told once its message is out,
    /// so the cancellation comes after what it cancels.
    private func cancelPending(messageID: String) async {
        guard let message = pending.removeValue(forKey: messageID) else { return }
        
        message.continuation.resume(throwing: CancellationError())
        
        await message.delivery.value
        
        guard !isClosed else { return }
        
        await sink.emit([
            "kind": "service.message_cancelled",
            "service": .string(service),
            "message_id": .string(messageID)
        ])
    }
}
