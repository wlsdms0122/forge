//
//  SkippedTable.swift
//  Forge
//
//  Created by JSilver on 12/25/26.
//

import Foundation

/// A table of the config that declares nothing for what it lacks or misspells.
package struct SkippedTable: Sendable, Equatable {
    // MARK: - Property
    /// The table's name without its brackets, e.g. `provider.local`.
    let table: String
    let reason: String
    
    var fields: JSONValue { ["table": .string(table), "reason": .string(reason)] }
    
    /// The line `serve` writes on stderr.
    var warning: String { "forge: [\(table)]: \(reason); skipped\n" }
    
    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}
