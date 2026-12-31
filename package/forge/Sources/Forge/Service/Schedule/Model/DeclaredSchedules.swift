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
    
    /// The ids of the tables that are written and give no schedule.
    private let skipped: Set<String>
    /// The packages that were read, and so write no more than is here.
    private let packages: Set<String>
    
    // MARK: - Initializer
    init(_ schedules: [DeclaredSchedule] = [], skipped: Set<String> = [], packages: Set<String> = []) {
        self.schedules = schedules
        self.skipped = skipped
        self.packages = packages
    }
    
    // MARK: - Public
    /// Whether a table that gives no schedule is written under the id.
    func isSkipped(_ id: String) -> Bool { skipped.contains { one in StoreScan.isSameID(one, id) } }
    
    /// Whether the schedule of the id may be there again: its table is skipped,
    /// or its package is not there.
    func mayReturn(_ id: String) -> Bool {
        isSkipped(id) || PackageAddress(id).map { address in !packages.contains(address.name) } ?? false
    }
    
    // MARK: - Private
}
