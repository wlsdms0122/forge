//
//  ServiceHandle.swift
//  Forge
//
//  Created by JSilver on 8/9/26.
//

import Foundation

actor ServiceHandle {
    // MARK: - Property
    let service: String
    let schema: JSONValue?
    
    private let sink: any EventSink
    
    private var pending: [String: CheckedContinuation<JSONValue, any Error>] = [:]
    private var isClosed = false

    private var left: ServiceUnavailable {
        ServiceUnavailable("service '\(service)' left without answering")
    }

    // MARK: - Initializer
    init(service: String, schema: JSONValue?, sink: any EventSink) {
        self.service = service
        self.schema = schema
        self.sink = sink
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
            "origin": envelope.origin.jsonValue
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
                
                pending[messageID] = continuation
                
                Task { await sink.emit(frame) }
            }
        } onCancel: {
            Task { [self] in await self.cancelPending(messageID: messageID) }
        }
    }
    
    func deliverResult(messageID: String, result: JSONValue) {
        guard let continuation = pending.removeValue(forKey: messageID) else { return }
        
        continuation.resume(returning: result)
    }
    
    func deliverError(messageID: String, message: String) {
        guard let continuation = pending.removeValue(forKey: messageID) else { return }
        
        continuation.resume(throwing: ServiceFailed(message))
    }
    
    // Ends the registration: nothing it still owes an answer waits on, nothing
    // is sent to it again, and the service behind it is told.
    func close() async {
        isClosed = true

        for (_, continuation) in pending {
            continuation.resume(throwing: left)
        }

        pending.removeAll()

        await sink.close()
    }
    
    // MARK: - Private
    private func cancelPending(messageID: String) {
        guard let continuation = pending.removeValue(forKey: messageID) else { return }
        
        continuation.resume(throwing: CancellationError())
    }
}
