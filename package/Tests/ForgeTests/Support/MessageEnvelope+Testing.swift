//
//  MessageEnvelope+Testing.swift
//  ForgeTests
//
//  Created by JSilver on 12/26/26.
//

@testable import Forge

extension MessageEnvelope {
    /// An envelope of a sender the test is not about.
    init(runID: String, origin: DispatchOrigin, rootID: String?, nodeID: String?, correlator: String?) {
        self.init(
            runID: runID,
            origin: origin,
            rootID: rootID,
            nodeID: nodeID,
            correlator: correlator,
            principal: "cli:t"
        )
    }
}
