//
//  PackageSet.swift
//  Forge
//
//  Created by JSilver on 12/30/26.
//

import Foundation

/// The packages one start finds.
struct PackageSet: Sendable {
    // MARK: - Property
    /// By the order of their names.
    let packages: [Package]
    /// The names the configuration turns off.
    let disabled: Set<String>
    /// What was to be there and is not, or not whole.
    let skipped: [SkippedTable]
    
    // MARK: - Initializer
    init(packages: [Package] = [], disabled: Set<String> = [], skipped: [SkippedTable] = []) {
        self.packages = packages
        self.disabled = disabled
        self.skipped = skipped
    }
    
    // MARK: - Public
    /// What the packages write of schedules, beside what the configuration does.
    func schedules(beside written: [DeclaredSchedule], skipped: Set<String>) -> DeclaredSchedules {
        DeclaredSchedules(
            written + packages.flatMap(\.schedules),
            skipped: packages.reduce(into: skipped) { ids, package in ids.formUnion(package.skippedSchedules) },
            packages: Set(packages.map(\.name))
        )
    }
    
    /// The packages that declare a service of the name.
    func declaring(_ service: String) -> [Package] {
        packages.filter { package in package.services.contains { declared in declared.name == service } }
    }
    
    // MARK: - Private
}
