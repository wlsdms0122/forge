//
//  DeclaredSchedule.swift
//  Forge
//
//  Created by JSilver on 12/30/26.
//

import Foundation

/// A schedule a file of settings writes, there for as long as it is written.
struct DeclaredSchedule: Sendable, Equatable {
    // MARK: - Property
    let schedule: Schedule
    /// The file it is written in.
    let file: URL
    /// The package whose file that is, or nil for the configuration.
    let package: String?
    
    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}
