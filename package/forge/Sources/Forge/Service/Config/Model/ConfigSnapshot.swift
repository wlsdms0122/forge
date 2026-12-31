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
    /// Puts a config read again in force. A key read at start alone keeps the
    /// entry it has, so each replacement finds it changed until a restart.
    func replace(with read: ConfigReport, invoke: InvokeConfiguration) -> ConfigChange {
        let held = Dictionary(uniqueKeysWithValues: report.entries.map { entry in (entry.key, entry) })
        let fresh = Dictionary(uniqueKeysWithValues: read.entries.map { entry in (entry.key, entry) })
        var applied = Set(held.keys).union(fresh.keys).filter { key in held[key]?.value != fresh[key]?.value }
        let restart = applied.filter { key in (fresh[key] ?? held[key])?.isReadAtStart == true }
        
        applied.subtract(restart)
        
        // The report has the path of the prompt's file, and not its text.
        if invoke.compaction.summary.request != self.invoke.compaction.summary.request {
            applied.insert("session.compaction_prompt")
        }
        
        report = ConfigReport(
            tomlPath: read.tomlPath,
            entries: report.entries.filter(\.isReadAtStart) + read.entries.filter { entry in !entry.isReadAtStart },
            skipped: read.skipped
        )
        self.invoke = invoke
        
        return ConfigChange(applied: applied.sorted(), restart: restart.sorted())
    }
    
    // MARK: - Private
}
