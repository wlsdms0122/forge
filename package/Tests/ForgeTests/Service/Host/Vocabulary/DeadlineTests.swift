//
//  DeadlineTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/24/26.
//

import Foundation
import Testing
@testable import Forge

@Suite("Deadline Tests")
struct DeadlineTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test(
        "A deadline too far for the clock to hold never comes, and the body returns",
        arguments: [1e10, 1e18, 1e21, Double.greatestFiniteMagnitude]
    )
    func aFarDeadlineNeverComes(seconds: Double) async throws {
        // Given
        let sut = Deadline(seconds: seconds)

        // When
        let answer = try await sut.run {
            try await Task.sleep(for: .milliseconds(50))

            return 42
        }

        // Then
        #expect(answer == 42)
    }

    @Test(
        "A deadline already past keeps the body from beginning, however far below zero",
        arguments: [0, -1, -1e21, -Double.greatestFiniteMagnitude, -Double.infinity]
    )
    func aPastDeadlineKeepsTheBodyFromBeginning(seconds: Double) async throws {
        // Given
        let sut = Deadline(seconds: seconds)

        // When
        let error = await #expect(throws: DeadlineExceeded.self) {
            try await sut.run { Issue.record("the body began") }
        }

        // Then
        #expect(error?.seconds == seconds)
    }

    // MARK: - Public
    // MARK: - Private
}
