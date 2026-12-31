//
//  ScheduleTable.swift
//  Forge
//
//  Created by JSilver on 12/30/26.
//

import Foundation

/// A table `[schedule.<name>]`, which the configuration and a package write alike.
struct ScheduleTable {
    // MARK: - Property
    let name: String
    
    private let workflow: String
    private let trigger: [String: JSONValue]
    private let concurrency: String?
    private let inputs: [String: JSONValue]?
    
    // MARK: - Initializer
    init(_ name: String, _ table: ConfigTable) throws {
        try table.admit(["workflow", "every", "at", "days", "timezone", "inputs", "concurrency"])
        
        var trigger: [String: JSONValue] = [:]
        
        for key in ["every", "at", "timezone"] { trigger[key] = try table.string(key).map(JSONValue.string) }
        
        trigger["days"] = try table.strings("days").map { days in .array(days.map(JSONValue.string)) }
        
        self.name = name
        self.workflow = try table.string("workflow") ?? ""
        self.trigger = trigger
        self.concurrency = try table.string("concurrency")
        self.inputs = try table.object("inputs")
    }
    
    // MARK: - Public
    /// The schedules the tables of one file declare. Of those whose names are one
    /// id none is there. `skip` hears of each table that gives no schedule.
    static func schedules(
        _ tables: [ScheduleTable],
        in file: URL,
        of package: String? = nil,
        skip: (_ name: String, _ reason: String) -> Void
    ) -> [DeclaredSchedule] {
        tables.compactMap { table in
            do throws(ScheduleDeclarationError) {
                let others = tables.filter { other in
                    other.name != table.name && ScheduleKey(other.name) == ScheduleKey(table.name)
                }
                
                if let other = others.first {
                    throw ScheduleDeclarationError("'\(table.name)' and '\(other.name)' are one id")
                }
                
                return DeclaredSchedule(schedule: try table.declared(in: package), file: file, package: package)
            } catch {
                skip(table.name, error.message)
                
                return nil
            }
        }
    }
    
    // MARK: - Private
    /// Whoever runs the instance wrote the table, or put the package there, so
    /// the schedule is one of theirs.
    private func declared(in package: String?) throws(ScheduleDeclarationError) -> Schedule {
        guard StoreScan.isSafeID(name) else {
            throw ScheduleDeclarationError("'\(name)' is no id of a schedule, which is 1 to 250 letters, digits, '.', '_' and '-', the first not '.'")
        }
        
        guard !workflow.isEmpty else { throw ScheduleDeclarationError("'workflow' (its path) required") }
        
        let written = concurrency ?? ConcurrencyPolicy.queue.rawValue
        
        guard let concurrency = ConcurrencyPolicy(rawValue: written) else {
            throw ScheduleDeclarationError("concurrency must be one of queue|skip|replace, given '\(written)'")
        }
        
        return Schedule(
            id: package.map { package in "\(package):\(name)" } ?? name,
            workflow: try path(in: package),
            trigger: try Trigger(reading: trigger),
            concurrency: concurrency,
            inputs: inputs,
            maker: Principal.administrator
        )
    }
    
    /// The workflow it starts, that of a package under its whole name.
    private func path(in package: String?) throws(ScheduleDeclarationError) -> String {
        guard let package else { return workflow }
        
        let path = PackageAddress(workflow) == nil && !workflow.hasPrefix("/") ? "\(package):\(workflow)" : workflow
        
        guard PackageAddress(path)?.name == package else {
            throw ScheduleDeclarationError("'\(workflow)' is no workflow of the package, and a package schedules its own alone")
        }
        
        return path
    }
}
