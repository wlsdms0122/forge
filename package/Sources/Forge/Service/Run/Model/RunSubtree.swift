//
//  RunSubtree.swift
//  Forge
//
//  Created by JSilver on 12/28/26.
//

import Foundation

/// A run and the runs below it, known from the events they tell.
struct RunSubtree: Sendable {
    /// Whether every run between the top and an event's run, itself among
    /// them, is awaited.
    enum Placement: Sendable {
        case awaited
        case unawaited
    }
    
    // MARK: - Property
    private let rootID: String
    private var placements: [String: Placement]
    
    // MARK: - Initializer
    init(of runID: String, rootID: String) {
        self.rootID = rootID
        self.placements = [runID: .awaited]
    }
    
    // MARK: - Public
    /// Where the run of the event is, nil where it is not in the subtree. A
    /// run is placed by its first event, and one above it tells of it first.
    mutating func place(_ event: WorkflowEvent) -> Placement? {
        guard event.rootID == rootID else { return nil }
        if let placement = placements[event.runID] { return placement }
        guard let parent = event.parentRunID.flatMap({ parent in placements[parent] }) else { return nil }
        
        let placement: Placement = event.asyncDispatch ? .unawaited : parent
        
        placements[event.runID] = placement
        
        return placement
    }
    
    // MARK: - Private
}
