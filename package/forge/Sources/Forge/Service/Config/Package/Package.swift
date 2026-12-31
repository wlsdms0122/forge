//
//  Package.swift
//  Forge
//
//  Created by JSilver on 12/30/26.
//

import Foundation

/// A folder of workflows and services that goes by one name.
struct Package: Sendable {
    // MARK: - Property
    let name: String
    let directory: URL
    let services: [ServiceConfig]
    
    /// Where an address of the package names its files.
    var workflowDirectory: URL { directory.appendingPathComponent("workflow", isDirectory: true) }
    
    // MARK: - Initializer
    // MARK: - Public
    /// Whether a text may name a package. `instance` is kept for a way to name
    /// the files of the instance itself.
    static func isName(_ text: String) -> Bool { ConfigTable.isName(text) && text != "instance" }
    
    // MARK: - Private
}
