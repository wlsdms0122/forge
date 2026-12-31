//
//  ServiceConfig.swift
//  Forge
//
//  Created by JSilver on 8/9/26.
//

import Foundation

struct ServiceConfig: Sendable, Equatable {
    // MARK: - Property
    let name: String
    let command: [String]
    let workingDirectory: URL?
    let environment: [String: String]
    let autoSpawn: Bool
    let spawnOnSend: Bool
    let logFile: URL?

    // MARK: - Initializer
    init(
        name: String,
        command: [String],
        workingDirectory: URL? = nil,
        environment: [String: String] = [:],
        autoSpawn: Bool = true,
        spawnOnSend: Bool = false,
        logFile: URL? = nil
    ) {
        self.name = name
        self.command = command
        self.workingDirectory = workingDirectory
        self.environment = environment
        self.autoSpawn = autoSpawn
        self.spawnOnSend = spawnOnSend
        self.logFile = logFile
    }

    // MARK: - Public
    // MARK: - Private
}
