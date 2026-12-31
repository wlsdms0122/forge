//
//  WorkflowCallFailed.swift
//  ForgeService
//
//  Created by JSilver on 12/31/26.
//

/// A run that did not start, or did not end well.
public struct WorkflowCallFailed: Error, Equatable {
    // MARK: - Property
    /// What forge said of it.
    public let reason: String
    
    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}
