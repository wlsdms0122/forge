//
//  Setting.swift
//  ForgeConformanceTests
//
//  Created by JSilver on 12/27/26.
//

import Yams

/// What an instance is before a case begins.
struct Setting: Sendable {
    // MARK: - Property
    static let names = ["shipped", "files", "executables", "config", "environment", "stopped"]
    
    /// Whether it holds the workflows and the policies that come with Forge.
    let isShipped: Bool
    /// The files under the home of the instance, each at its path.
    let files: [String: String]
    /// Files that are written as programs.
    let executables: [String: String]
    let configuration: String
    let environment: [String: String]
    /// Whether the daemon waits for a `restart` to begin.
    let isStopped: Bool
    
    // MARK: - Initializer
    init(_ entries: [String: Node]) throws {
        self.isShipped = entries["shipped"]?.bool ?? false
        self.files = try entries["files"]?.textEntries() ?? [:]
        self.executables = try entries["executables"]?.textEntries() ?? [:]
        self.configuration = try entries["config"]?.text() ?? """
            [provider.claude]
            kind = "claude-cli"
            executable = "<agent>"
            """
        self.environment = try entries["environment"]?.textEntries() ?? [:]
        self.isStopped = entries["stopped"]?.bool ?? false
    }
    
    // MARK: - Public
    // MARK: - Private
}
