//
//  ScheduleStanding.swift
//  Forge
//
//  Created by JSilver on 12/30/26.
//

import Foundation

/// What is kept of a schedule that is written in a file: the file says what it
/// is, and not since when, nor whether somebody has disabled it.
struct ScheduleStanding: Sendable, Equatable {
    // MARK: - Property
    let seenAt: Date
    var isEnabled = true
    /// Since when it counts, where that is not since it was seen: when it was
    /// enabled, or its trigger became the one it has.
    var countsFrom: Date?
    /// The trigger it counts by, or nil while its table gives no schedule.
    var trigger: String?
    
    var json: [String: Any] {
        var object: [String: Any] = ["seen_at": ISO8601.string(seenAt), "enabled": isEnabled]
        object["counts_from"] = countsFrom.map(ISO8601.string)
        object["trigger"] = trigger
        
        return object
    }
    
    // MARK: - Initializer
    init(seenAt: Date, trigger: String?) {
        self.seenAt = seenAt
        self.trigger = trigger
    }
    
    init?(json: Any) {
        guard
            let object = json as? [String: Any],
            let seenAt = (object["seen_at"] as? String).flatMap(ISO8601.parse),
            let isEnabled = object["enabled"] as? Bool
        else {
            return nil
        }
        
        self.init(seenAt: seenAt, trigger: object["trigger"] as? String)
        self.isEnabled = isEnabled
        self.countsFrom = (object["counts_from"] as? String).flatMap(ISO8601.parse)
    }
    
    // MARK: - Public
    // MARK: - Private
}
