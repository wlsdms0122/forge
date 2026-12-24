//
//  ConfigSnapshot.swift
//  Forge
//
//  Created by JSilver on 8/8/26.
//

import Foundation

/// The configuration the daemon has in force.
actor ConfigSnapshot {
    // MARK: - Property
    private(set) var report: ConfigReport
    private(set) var invoke: InvokeConfiguration

    // MARK: - Initializer
    init(_ report: ConfigReport, invoke: InvokeConfiguration) {
        self.report = report
        self.invoke = invoke
    }

    // MARK: - Public
    func updateServices(from new: ConfigReport) {
        let kept = report.entries.filter { entry in !entry.key.hasPrefix("service.") }
        let fresh = new.entries.filter { entry in entry.key.hasPrefix("service.") }
        report = ConfigReport(tomlPath: new.tomlPath ?? report.tomlPath, entries: kept + fresh)
    }

    // MARK: - Private
}
