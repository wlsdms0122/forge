//
//  ServiceBus.swift
//  Forge
//
//  Created by JSilver on 8/8/26.
//

import Foundation

actor ServiceBus {
    // MARK: - Property
    private var handles: [String: ServiceHandle] = [:]
    
    // MARK: - Initializer
    init() {
    }
    
    // MARK: - Public
    // The last to register a name has it: the registration before it is ended.
    func register(
        service: String,
        schema: JSONValue?,
        sink: any EventSink,
        acknowledgement: JSONValue? = nil
    ) async -> ServiceHandle {
        // The name is the handle's before this actor answers anyone who saw
        // the acknowledgement.
        let handle = ServiceHandle(
            service: service,
            schema: schema,
            sink: sink,
            acknowledgement: acknowledgement
        )
        let existing = handles.updateValue(handle, forKey: service)

        await existing?.close()

        return handle
    }
    
    func unregister(service: String, handle: ServiceHandle) async {
        guard handles[service] === handle else { return }
        
        handles.removeValue(forKey: service)
        
        await handle.close()
    }
    
    func handle(service: String) -> ServiceHandle? {
        handles[service]
    }
    
    func listing() -> [(String, JSONValue?)] {
        var listing: [(String, JSONValue?)] = []
        
        for (name, handle) in handles {
            listing.append((name, handle.schema))
        }
        
        return listing.sorted { left, right in left.0 < right.0 }
    }
    
    func deliverResult(service: String, messageID: String, result: JSONValue) async {
        guard let handle = handles[service] else { return }
        
        await handle.deliverResult(messageID: messageID, result: result)
    }
    
    func deliverError(service: String, messageID: String, message: String) async {
        guard let handle = handles[service] else { return }
        
        await handle.deliverError(messageID: messageID, message: message)
    }
    
    // MARK: - Private
}
