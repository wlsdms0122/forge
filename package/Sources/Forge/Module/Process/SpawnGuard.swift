//
//  SpawnGuard.swift
//  Forge
//
//  Created by JSilver on 8/9/26.
//

import Foundation

/// Has the process ended by whichever comes second, its start or the
/// cancellation of the task that starts it.
final class SpawnGuard: @unchecked Sendable {
    // MARK: - Property
    private let lock = NSLock()
    private var isCancelled = false
    private var process: ChildProcess?

    // MARK: - Initializer
    // MARK: - Public
    /// Whether the task was cancelled already, and the process is to end.
    func start(_ process: ChildProcess) -> Bool {
        lock.withLock {
            self.process = process

            return isCancelled
        }
    }

    /// The process that is to end, where it has started.
    func cancel() -> ChildProcess? {
        lock.withLock {
            isCancelled = true

            return process
        }
    }

    // MARK: - Private
}
