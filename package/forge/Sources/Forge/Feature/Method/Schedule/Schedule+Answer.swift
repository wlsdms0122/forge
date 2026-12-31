//
//  Schedule+Answer.swift
//  Forge
//
//  Created by JSilver on 12/31/26.
//

import Foundation

extension Schedule {
    // MARK: - Public
    /// What a request that made it or changed it is answered with.
    func answer() throws -> JSONValue {
        var out: [String: JSONValue] = [
            "id": .string(id),
            "workflow": .string(workflow),
            "trigger": try JSONValue(encoding: trigger)
        ]
        
        if let slot = trigger.onlySlot { out["fire_at"] = .string(ISO8601.string(slot)) }
        
        return .object(out)
    }
}
