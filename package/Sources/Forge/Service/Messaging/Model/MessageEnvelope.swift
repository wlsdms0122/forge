//
//  MessageEnvelope.swift
//  Forge
//
//  Created by JSilver on 8/9/26.
//

import Foundation

struct MessageEnvelope: Sendable {
    // MARK: - Property
    let runID: String
    let origin: DispatchOrigin
    let rootID: String?
    let nodeID: String?
    let correlator: String?
    let principal: String
    
    // MARK: - Initializer
    init(
        runID: String,
        origin: DispatchOrigin,
        rootID: String?,
        nodeID: String?,
        correlator: String?,
        principal: String
    ) {
        self.runID = runID
        self.origin = origin
        self.rootID = rootID
        self.nodeID = nodeID
        self.correlator = correlator
        self.principal = principal
    }
    
    // MARK: - Public
    // MARK: - Private
}
