//
//  SessionHoldMethod.swift
//  Forge
//
//  Created by JSilver on 12/9/26.
//

import Foundation

// Holds a session's name for a process outside the daemon, in the same line
// as the invokes that name it, until the connection that asked closes.
struct SessionHoldMethod: Sendable {
    // MARK: - Property
    let store: SessionStore
    
    // MARK: - Initializer
    init(store: SessionStore) {
        self.store = store
    }
    
    // MARK: - Public
    func handle(_ request: RPCRequest, sink: any EventSink) async throws {
        guard let name = request.params["name"]?.stringValue, !name.isEmpty else {
            throw ProtocolError("session.hold: 'name' (string) required")
        }
        guard let pid = request.params["pid"]?.intValue else {
            throw ProtocolError("session.hold: 'pid' (int) required")
        }
        guard let command = request.params["command"]?.stringValue else {
            throw ProtocolError("session.hold: 'command' (string) required")
        }
        
        let sessionName = try SessionName(name)
        
        // There is no conversation to speak through without a record.
        _ = try await store.entry(sessionName)
        
        try await store.acquire(sessionName, as: .hold(pid: pid, command: command))
        
        do {
            await sink.emit([
                "id": .string(request.id),
                "result": ["session": try await store.entry(sessionName).json()]
            ])
            
            // The connection closing cancels this task.
            while true {
                try await Task.sleep(for: .seconds(3600))
            }
        } catch {
            await leave(sessionName)

            throw error
        }
    }

    // MARK: - Private
    // The conversation was last used now. Its size stays what the daemon last
    // measured; what was said through it while it was held is not known here.
    private func leave(_ name: SessionName) async {
        if var record = try? await store.record(name) {
            record.usedAt = ISO8601.string(Date())
            try? await store.write(record, for: name)
        }

        await store.release(name)
    }
}
