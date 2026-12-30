//
//  String+MadeSchedule.swift
//  ForgeTests
//
//  Created by JSilver on 12/31/26.
//

@testable import Forge
import Foundation

extension String {
    // MARK: - Public
    /// The file of a schedule that was made, of what this writes of it: the daemon keeps the rest
    /// beside that. One that fires once was made long ago, so its time may have passed since.
    func made(
        by maker: String = Principal.administrator,
        enabled: Bool = true,
        at moment: Date = Date()
    ) -> String {
        let trigger = split(separator: "\n").filter { line in
            ["once:", "every:", "at:", "days:", "timezone:"].contains { key in line.hasPrefix(key) }
        }
        let isOneShot = trigger.contains { line in line.hasPrefix("once:") }
        let since = ISO8601.preciseString(isOneShot ? Date(timeIntervalSince1970: 0) : moment)
        
        return ([
            self,
            "maker: \"\(maker)\"",
            "enabled: \(enabled)",
            "created_at: \(since)",
            "counts_from: \(since)",
            "counts_by:"
        ] + trigger.map { line in "  \(line)" }).joined(separator: "\n")
    }
    
    // MARK: - Private
}
