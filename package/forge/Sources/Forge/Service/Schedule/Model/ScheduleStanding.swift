//
//  ScheduleStanding.swift
//  Forge
//
//  Created by JSilver on 12/30/26.
//

import Foundation

/// What is kept of a schedule beside what it is: since when it is there and
/// counts, and whether it fires.
struct ScheduleStanding: Sendable, Equatable, Codable {
    enum CodingKeys: String, CodingKey, CaseIterable {
        case createdAt = "created_at"
        case isEnabled = "enabled"
        case countsFrom = "counts_from"
        case countsBy = "counts_by"
    }
    
    // MARK: - Property
    /// When it was made, or the table that writes it was first read.
    let createdAt: Date
    private(set) var isEnabled: Bool
    /// A slot at this moment or before is none of its slots.
    private(set) var countsFrom: Date
    /// The trigger whose slots it counts, or nil while it does not stand: a
    /// written one has its id, or its table gives no schedule.
    private(set) var countsBy: Trigger?
    
    // MARK: - Initializer
    /// One that is there from the moment on, enabled.
    init(from moment: Date, by trigger: Trigger) {
        self.createdAt = moment
        self.isEnabled = true
        self.countsFrom = moment
        self.countsBy = trigger
    }
    
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        
        self.createdAt = try Self.moment(.createdAt, in: container)
        self.isEnabled = try container.decode(Bool.self, forKey: .isEnabled)
        self.countsFrom = try Self.moment(.countsFrom, in: container)
        self.countsBy = try container.decodeIfPresent(Trigger.self, forKey: .countsBy)
    }
    
    // MARK: - Public
    /// Counting by the trigger: from the moment on where it did not until now.
    func counting(by trigger: Trigger, at moment: Date) -> ScheduleStanding {
        guard countsBy != trigger else { return self }
        
        var next = self
        next.countsBy = trigger
        next.countsFrom = moment
        
        return next
    }
    
    /// Not standing, so that it counts anew once it does.
    func givingWay() -> ScheduleStanding {
        var next = self
        next.countsBy = nil
        
        return next
    }
    
    /// Firing or not. Enabled, it counts from the moment on.
    func enabled(_ isEnabled: Bool, at moment: Date) -> ScheduleStanding {
        guard self.isEnabled != isEnabled else { return self }
        
        var next = self
        next.isEnabled = isEnabled
        
        if isEnabled { next.countsFrom = moment }
        
        return next
    }
    
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        
        try container.encode(ISO8601.preciseString(createdAt), forKey: .createdAt)
        try container.encode(isEnabled, forKey: .isEnabled)
        try container.encode(ISO8601.preciseString(countsFrom), forKey: .countsFrom)
        try container.encodeIfPresent(countsBy, forKey: .countsBy)
    }
    
    // MARK: - Private
    private static func moment(
        _ key: CodingKeys,
        in container: KeyedDecodingContainer<CodingKeys>
    ) throws -> Date {
        let text = try container.decode(String.self, forKey: key)
        
        guard let moment = ISO8601.parse(text) else {
            throw DecodingError.dataCorruptedError(
                forKey: key,
                in: container,
                debugDescription: "'\(key.stringValue)' is no moment: '\(text)'"
            )
        }
        
        return moment
    }
}
