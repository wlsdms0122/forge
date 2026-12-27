//
//  SessionEntry.swift
//  Forge
//
//  Created by JSilver on 11/22/26.
//

import Foundation

// A session as the store shows it: its record, and where its line stands.
// What was said in it is not shown, since any run may ask for the entry.
struct SessionEntry: Sendable, Equatable {
    // MARK: - Property
    let name: SessionName
    let record: SessionRecord
    let holder: SessionHolder?
    let waiting: Int
    
    // MARK: - Initializer
    // MARK: - Public
    func json() throws -> JSONValue {
        var object = try JSONValue(encoding: record).objectValue ?? [:]
        object["summary"] = nil
        object["is_compacted"] = nil
        object["handle"] = record.handle.objectValue.map { handle in
            .object(handle.filter { key, _ in key != AgentLoopBackend.messagesKey })
        }
        object["name"] = .string(name.rawValue)
        object["holder"] = holder?.jsonValue
        object["waiting"] = .int(waiting)
        
        return .object(object)
    }
    
    // MARK: - Private
}
