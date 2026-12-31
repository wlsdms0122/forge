//
//  UserHome.swift
//  Forge
//
//  Created by JSilver on 12/31/26.
//

import Foundation

/// The home of the user as a process of an environment finds it: the folder
/// `HOME` names, or the account's where that is unset or empty.
struct UserHome {
    // MARK: - Property
    let folder: URL
    
    // MARK: - Initializer
    init(environment: [String: String] = ProcessInfo.processInfo.environment) {
        if let named = environment["HOME"], !named.isEmpty {
            self.folder = URL(fileURLWithPath: named, isDirectory: true)
        } else {
            self.folder = FileManager.default.homeDirectoryForCurrentUser
        }
    }
    
    // MARK: - Public
    /// A path as it is written, a `~` at its beginning replaced by this home.
    /// `~name` is the home of the account of that name.
    func expand(_ path: String) -> String {
        guard path == "~" || path.hasPrefix("~/") else {
            return (path as NSString).expandingTildeInPath
        }
        
        return (folder.path as NSString).appendingPathComponent(String(path.dropFirst()))
    }
    
    // MARK: - Private
}
