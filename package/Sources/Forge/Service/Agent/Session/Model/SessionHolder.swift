//
//  SessionHolder.swift
//  Forge
//
//  Created by JSilver on 12/9/26.
//

import Foundation

/// Who speaks through a session while it holds the name: an `invoke`, or a
/// process outside the daemon that took the name with `session.hold`.
enum SessionHolder: Sendable, Equatable {
    case invoke(runID: String?)
    case hold(pid: Int, command: String)
    
    // MARK: - Property
    var jsonValue: JSONValue {
        switch self {
        case let .invoke(runID):
            var object: [String: JSONValue] = ["kind": "invoke"]
            
            if let runID { object["run_id"] = .string(runID) }
            
            return .object(object)
        
        case let .hold(pid, command):
            return ["kind": "hold", "pid": .int(pid), "command": .string(command)]
        }
    }
    
    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}
