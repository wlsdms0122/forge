//
//  DeclaredSchedules.swift
//  Forge
//
//  Created by JSilver on 12/30/26.
//

import Foundation

/// What the configuration and the packages write of schedules.
struct DeclaredSchedules: Sendable {
    // MARK: - Property
    let schedules: [DeclaredSchedule]
    
    /// Those whose tables are written and give no schedule.
    private let skipped: Set<ScheduleKey>
    /// The packages that were read, and so write no more than is here.
    private let packages: Set<String>
    
    // MARK: - Initializer
    init(_ schedules: [DeclaredSchedule] = [], skipped: Set<String> = [], packages: Set<String> = []) {
        self.schedules = schedules
        self.skipped = Set(skipped.map(ScheduleKey.init))
        self.packages = packages
    }
    
    // MARK: - Public
    /// Whether a table that gives no schedule is written under the key.
    func isSkipped(_ key: ScheduleKey) -> Bool { skipped.contains(key) }
    
    /// Whether the schedule of the key may be there again: its table is
    /// skipped, or its package is not there.
    func mayReturn(_ key: ScheduleKey) -> Bool {
        isSkipped(key) || PackageAddress(key.text).map { address in !packages.contains(address.name) } ?? false
    }
    
    // MARK: - Private
}
