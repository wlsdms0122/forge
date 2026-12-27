//
//  WorkRegistry.swift
//  Forge
//
//  Created by JSilver on 8/8/26.
//

import Foundation

actor WorkRegistry {
    // MARK: - Property
    private var byRun: [String: WorkRecord] = [:]
    
    // MARK: - Initializer
    init() {
    }
    
    // MARK: - Public
    func register(_ record: WorkRecord) {
        byRun[record.runID] = record
    }
    
    func lookup(runID: String) -> WorkRecord? {
        byRun[runID]
    }
    
    func requireLiveRecord(runID: String?, context: String) throws -> WorkRecord? {
        guard let runID else { return nil }
        
        return try liveRecord(of: runID, context: context)
    }
    
    func liveRecord(of runID: String, context: String) throws -> WorkRecord {
        guard let record = byRun[runID] else {
            throw TokenRejected(
                "\(context): workflow token for finished run '\(runID)'"
                    + ": a run-scoped token dies with its run"
            )
        }
        
        return record
    }
    
    func updateSpan(runID: String, nodeID: String?) {
        guard let record = byRun[runID] else { return }
        
        byRun[runID] = record.withNodeID(nodeID)
    }
    
    func release(runID: String) {
        byRun.removeValue(forKey: runID)
    }
    
    // MARK: - Private
}
