//
//  ServiceTable.swift
//  Forge
//
//  Created by JSilver on 12/30/26.
//

import Foundation

/// A table `[service.<name>]`, which the configuration and a package write alike.
struct ServiceTable {
    // MARK: - Property
    let name: String
    
    private let command: [String]
    private let workingDirectory: String?
    private let environment: [String: String]
    private let autoSpawn: Bool?
    private let spawnOnSend: Bool
    private let logFile: String?
    
    var hasCommand: Bool { !command.isEmpty }
    
    // MARK: - Initializer
    init(_ name: String, _ table: ConfigTable) throws {
        try table.requireName(name)
        
        try table.admit([
            "command",
            "working_directory",
            "environment",
            "auto_spawn",
            "spawn_on_send",
            "log_file"
        ])
        
        var environment: [String: String] = [:]
        
        if let written = try table.table("environment") {
            for key in written.keys { environment[key] = try written.string(key) }
        }
        
        self.name = name
        self.command = try table.strings("command") ?? []
        self.workingDirectory = try table.path("working_directory")
        self.environment = environment
        self.autoSpawn = try table.bool("auto_spawn")
        self.spawnOnSend = try table.bool("spawn_on_send") ?? false
        self.logFile = try table.path("log_file")
    }
    
    // MARK: - Public
    /// The service it declares, each relative path of it under the folder of the
    /// file that holds the table.
    func declared(under folder: URL) throws(ServiceDeclarationError) -> ServiceConfig {
        guard let program = command.first else {
            throw ServiceDeclarationError("'command' (non-empty string array) required")
        }
        
        let isPath = program.contains("/")
        
        return ServiceConfig(
            name: name,
            command: [isPath ? path(program, under: folder) : program] + command.dropFirst(),
            workingDirectory: workingDirectory.map { path in ConfigTable.url(path, under: folder) },
            environment: environment,
            autoSpawn: autoSpawn ?? !spawnOnSend,
            spawnOnSend: spawnOnSend,
            logFile: logFile.map { path in ConfigTable.url(path, under: folder) }
        )
    }
    
    // MARK: - Private
    /// A program by its path. An absolute one stays as it is written.
    private func path(_ program: String, under folder: URL) -> String {
        program.hasPrefix("/") ? program : ConfigTable.url(program, under: folder).path
    }
}
