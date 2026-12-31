//
//  Package.swift
//  Forge
//
//  Created by JSilver on 12/30/26.
//

import Foundation

/// A folder of workflows, services and schedules that goes by one name.
struct Package: Sendable {
    // MARK: - Property
    let name: String
    let directory: URL
    let services: [ServiceConfig]
    var schedules: [DeclaredSchedule] = []
    /// The ids of the schedules it writes and that give none.
    var skippedSchedules: Set<String> = []
    
    /// Where an address of the package names its files.
    var workflowDirectory: URL { directory.appendingPathComponent("workflow", isDirectory: true) }
    
    // MARK: - Initializer
    // MARK: - Public
    /// Whether a text may name a package. `instance` is kept for a way to name
    /// the files of the instance itself.
    static func isName(_ text: String) -> Bool { ConfigTable.isName(text) && text != "instance" }
    
    // MARK: - Private
}
