//
//  PackageAddress.swift
//  Forge
//
//  Created by JSilver on 12/30/26.
//

import Foundation

/// A path that names a file of a package: `<name>:<path>`. The colon is in
/// the first part of the path, so any other relative path, and every absolute
/// one, is no address.
struct PackageAddress: Sendable, Equatable {
    // MARK: - Property
    let name: String
    /// The path under the package's workflow directory.
    let path: String
    
    // MARK: - Initializer
    init?(_ path: String) {
        guard
            let colon = path.firstIndex(of: ":"),
            !path[..<colon].contains("/")
        else {
            return nil
        }
        
        self.name = String(path[..<colon])
        self.path = String(path[path.index(after: colon)...])
    }
    
    // MARK: - Public
    /// The whole name of what a path means where a workflow at this address
    /// writes it: one that is relative and has no name in front is the package's.
    func naming(_ path: String) -> String {
        guard !path.isEmpty, !path.hasPrefix("/"), PackageAddress(path) == nil else { return path }
        
        return "\(name):\(path)"
    }
    
    // MARK: - Private
}
