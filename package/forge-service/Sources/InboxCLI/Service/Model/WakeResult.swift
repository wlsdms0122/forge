//
//  WakeResult.swift
//  InboxCLI
//
//  Created by JSilver on 12/31/26.
//

/// What the workflow that wakes whoever left an answered question answers.
struct WakeResult: Codable, Equatable {
    // MARK: - Property
    static let workflow = "inbox:wake.yaml"
    
    /// The groups whose sessions were started.
    let woken: [String]
    /// The groups whose answers wait and that nobody was started for.
    let left: [UnwokenGroup]
    
    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}
