//
//  ServiceLog.swift
//  Forge
//
//  Created by JSilver on 12/30/26.
//

import Foundation

/// The log of a service, from where its latest process began to write.
struct ServiceLog: Sendable {
    // MARK: - Property
    let file: URL
    let start: UInt64
    
    var hasGrown: Bool {
        // The attributes of a link are its own, and `start` is of the file it leads to.
        let path = file.resolvingSymlinksInPath().path
        let size = try? FileManager.default.attributesOfItem(atPath: path)[.size] as? UInt64
        
        return (size ?? 0) > start
    }
    
    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}
