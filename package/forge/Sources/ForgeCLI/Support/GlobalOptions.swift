//
//  GlobalOptions.swift
//  ForgeCLI
//
//  Created by JSilver on 8/9/26.
//

import ArgumentParser
import Foundation

struct GlobalOptions: ParsableArguments {
    // MARK: - Property
    @Option(help: "Instance name — selects the daemon socket (default: default).")
    var instance: String?
    
    @Option(help: "The token to speak with (overrides FORGE_ACCESS_TOKEN). Without either, you ask as whoever runs the instance.")
    var token: String?
    
    // MARK: - Initializer
    // MARK: - Public
    /// The token to speak with, or nil to ask without one. An empty one ends the
    /// command by `refuse`: whoever wrote it meant to hand one, and without it
    /// would be taken for the owner of the instance.
    func resolvedToken(orRefuse refuse: (_ message: String) -> Never) -> String? {
        let fromEnvironment = ProcessInfo.processInfo.environment["FORGE_ACCESS_TOKEN"]
        
        guard let token = token ?? fromEnvironment else { return nil }
        guard !token.isEmpty else {
            refuse(
                "\(self.token == nil ? "FORGE_ACCESS_TOKEN" : "--token") is empty:"
                    + " write a token, or leave it out to ask as whoever runs the instance"
            )
        }
        
        return token
    }
    
    // MARK: - Private
}
