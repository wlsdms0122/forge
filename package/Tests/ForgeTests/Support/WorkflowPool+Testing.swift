//
//  WorkflowPool+Testing.swift
//  ForgeTests
//
//  Created by JSilver on 12/26/26.
//

@testable import Forge

extension WorkflowPool {
    /// Registers a run no other run started and something awaits.
    func register(
        runID: String,
        workflowName: String,
        rootID: String,
        origin: DispatchOrigin,
        principal: String
    ) throws {
        try register(
            runID: runID,
            workflowName: workflowName,
            rootID: rootID,
            parentRunID: nil,
            origin: origin,
            principal: principal,
            mode: .awaited
        )
    }
    
    /// Registers a run under the parent, or a root without one.
    func register(_ runID: String, under parentRunID: String? = nil, mode: DispatchMode = .awaited) throws {
        try register(
            runID: runID,
            workflowName: "\(runID).yaml",
            rootID: parentRunID.flatMap { parent in run(parent)?.rootID } ?? runID,
            parentRunID: parentRunID,
            origin: .manual,
            principal: "cli:t",
            mode: mode
        )
    }
    
    /// Takes out a run that returned.
    func unregister(runID: String) {
        unregister(runID: runID, durationMs: 1, failure: nil)
    }
}
