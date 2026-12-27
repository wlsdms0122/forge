//
//  ConcurrentWorkIsolating.swift
//  Forge
//
//  Created by JSilver on 12/28/26.
//

import Foundation

/// Runs a piece of a fan-out apart from what the task around the fan-out
/// holds for itself alone.
protocol ConcurrentWorkIsolating: Sendable {
    func isolate<T: Sendable>(_ work: @Sendable () async throws -> T) async throws -> T
}
