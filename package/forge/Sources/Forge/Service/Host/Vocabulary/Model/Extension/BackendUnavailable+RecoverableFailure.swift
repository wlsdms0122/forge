//
//  BackendUnavailable+RecoverableFailure.swift
//  Forge
//
//  Created by JSilver on 12/31/26.
//

import Foundation
import Warp

/// A backend that could not be reached or answered with a server error is a
/// failure a workflow's `catch` may take.
extension BackendUnavailable: Warp.RecoverableFailure {
    static let type = "unavailable"
    
    var type: String { Self.type }
}
