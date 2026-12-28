//
//  ForgeExecutable.swift
//  ForgeService
//
//  Created by JSilver on 12/25/26.
//

import Foundation

/// The `forge` this process speaks through: the one `FORGE_BIN` names, which a
/// daemon sets for what it starts, or the one on `PATH`. The instance and the
/// token pass on in the environment, unread.
struct ForgeExecutable {
    // MARK: - Property
    private let path: String?
    
    // MARK: - Initializer
    init(environment: [String: String] = ProcessInfo.processInfo.environment) {
        self.path = environment["FORGE_BIN"].flatMap { path in path.isEmpty ? nil : path }
    }
    
    // MARK: - Public
    func process(_ arguments: [String]) -> Process {
        let process = Process()
        
        if let path {
            // `Process` does not start a program by a relative URL that leads up.
            process.executableURL = URL(fileURLWithPath: path).absoluteURL
            process.arguments = arguments
        } else {
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = ["forge"] + arguments
        }
        
        return process
    }
    
    // MARK: - Private
}
