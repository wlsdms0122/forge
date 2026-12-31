//
//  WallClockAlarmTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/31/26.
//

import Foundation
import Testing
@testable import Forge

@Suite("WallClockAlarm Tests")
struct WallClockAlarmTests {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Test
    @Test("It rings once the moment is there, and at once for one that has passed", arguments: [0.3, -3_600])
    func ringsAtItsMoment(ahead: TimeInterval) async throws {
        // Given
        let (rings, bell) = AsyncStream.makeStream(of: Date.self)
        let sut = WallClockAlarm { bell.yield(Date()) }
        let moment = Date().addingTimeInterval(ahead)

        // When
        sut.set(for: moment)
        let rung = await rings.first { _ in true }

        // Then
        #expect(try #require(rung).timeIntervalSince(moment) > -0.01)
    }

    @Test("Set again, it rings for the later setting alone")
    func ringsForTheLastSetting() async throws {
        // Given
        let (rings, bell) = AsyncStream.makeStream(of: Date.self)
        let sut = WallClockAlarm { bell.yield(Date()) }
        let moment = Date().addingTimeInterval(0.6)

        // When
        sut.set(for: Date().addingTimeInterval(0.3))
        sut.set(for: Date().addingTimeInterval(86_400))
        sut.set(for: moment)
        let rung = await rings.first { _ in true }

        // Then
        #expect(try #require(rung).timeIntervalSince(moment) > -0.01)
    }

    // MARK: - Public
    // MARK: - Private
}
