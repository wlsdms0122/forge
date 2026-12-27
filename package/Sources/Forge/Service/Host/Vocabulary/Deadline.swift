//
//  Deadline.swift
//  Forge
//
//  Created by JSilver on 10/25/26.
//

import Foundation
import Warp

// The time a step's body may take. A body still running at the deadline is
// cancelled and the step fails with DeadlineExceeded. Seconds that are not
// positive have passed before the body begins, and without seconds it runs
// unbounded.
struct Deadline {
    // MARK: - Property
    // The longest wait a deadline asks of the clock, some 31 years. `Duration`
    // traps on seconds it cannot hold, which ends the process.
    private static let longestWait: Double = 1_000_000_000

    let seconds: Double?
    
    // MARK: - Initializer
    // MARK: - Public
    func run<T: Sendable>(_ body: @escaping @Sendable () async throws -> T) async throws -> T {
        guard let seconds else { return try await body() }
        guard seconds > 0 else { throw DeadlineExceeded(seconds: seconds) }
        
        return try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask {
                try await body()
            }
            group.addTask {
                try await Task.sleep(for: .seconds(min(seconds, Self.longestWait)))
                
                throw DeadlineExceeded(seconds: seconds)
            }
            
            guard let first = try await group.next() else {
                throw RunRefused("deadline group finished without a result")
            }
            
            group.cancelAll()
            
            return first
        }
    }
    
    // MARK: - Private
}
