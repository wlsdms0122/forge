//
//  ServiceStatusRecord.swift
//  Forge
//
//  Created by JSilver on 8/9/26.
//

import Foundation

struct ServiceStatusRecord: Sendable {
    // MARK: - Property
    let name: String
    let state: String
    let pid: Int32?
    let startedAt: Date?
    let lastExitCode: Int32?
    let autoSpawn: Bool
    /// Whether it is as it stays until something happens to it, and not on its
    /// way there.
    let isSettled: Bool
    /// Why it is not there though it is to be.
    let reason: String?
    /// Its log, where that may say more of the reason.
    let logFile: URL?
    
    var fields: [String: JSONValue] {
        var object = shortfall ?? [:]
        object["name"] = .string(name)
        object["state"] = .string(state)
        object["auto_spawn"] = .bool(autoSpawn)
        
        if let pid { object["pid"] = .int(Int(pid)) }
        
        if let startedAt {
            object["started_at"] = .string(ISO8601DateFormatter().string(from: startedAt))
        }
        
        if let lastExitCode { object["last_exit_code"] = .int(Int(lastExitCode)) }
        
        return object
    }
    
    var shortfall: [String: JSONValue]? {
        guard let reason else { return nil }
        
        var object: [String: JSONValue] = ["reason": .string(reason)]
        
        if let logFile { object["log_file"] = .string(logFile.path) }
        
        return object
    }
    
    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}
