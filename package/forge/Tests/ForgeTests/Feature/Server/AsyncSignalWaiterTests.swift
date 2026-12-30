//
//  AsyncSignalWaiterTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/24/26.
//

import Foundation
import Testing
@testable import Forge

@Suite("AsyncSignalWaiter Tests")
struct AsyncSignalWaiterTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("A signal that comes before the wait ends it, and does not end the process", .timeLimit(.minutes(1)))
    func signalBeforeTheWaitIsKept() async throws {
        // Given
        let sut = AsyncSignalWaiter([SIGUSR2])

        // When
        kill(getpid(), SIGUSR2)
        try await Task.sleep(for: .milliseconds(100))

        // Then
        await sut.wait()
    }

    // MARK: - Private
}
