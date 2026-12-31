//
//  DaemonState.swift
//  Forge
//
//  Created by JSilver on 12/30/26.
//

/// How the daemon stands with what its configuration names.
package enum DaemonState: String, Sendable {
    /// Something is on its way.
    case starting
    case ready
    /// Something is not there, and is not on its way.
    case degraded
    /// The daemon is ending.
    case stopping
}
