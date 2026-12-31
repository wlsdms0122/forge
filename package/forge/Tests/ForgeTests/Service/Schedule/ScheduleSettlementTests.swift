//
//  ScheduleSettlementTests.swift
//  ForgeTests
//
//  Created by JSilver on 12/31/26.
//

@testable import Forge
import Foundation
import Testing

/// Which schedule stands under an id, as what was made and what is written of it change.
@Suite("ScheduleSettlement Tests")
struct ScheduleSettlementTests {
    /// What there is under the id as it is settled, and what comes of it.
    struct Situation: CustomTestStringConvertible {
        // MARK: - Property
        let testDescription: String
        var made: Trigger?
        var madeBy: Trigger?
        var isUnread = false
        var kept: Trigger??
        var written: Trigger?
        var isSkipped = false
        var isAway = false
        
        /// Whether the one that was made counts from now, or nil where it does not stand.
        var madeCountsAnew: Bool?
        /// As above, of the one that is written.
        var writtenCountsAnew: Bool?
        var isKept = false
        var isRenewed = false
        
        // MARK: - Initializer
        // MARK: - Public
        // MARK: - Private
    }
    
    // MARK: - Property
    private static let hourly = Trigger.every(Interval(seconds: 3_600))
    private static let daily = Trigger.at(hour: 9, minute: 0, days: [], timezone: .utc)
    
    private static let situations: [Situation] = [
        Situation(testDescription: "made, as it was", made: hourly, madeBy: hourly, madeCountsAnew: false),
        Situation(testDescription: "made, its trigger another", made: daily, madeBy: hourly, madeCountsAnew: true),
        Situation(testDescription: "made, and back", made: hourly, madeCountsAnew: true),
        Situation(testDescription: "written for the first time", written: hourly, writtenCountsAnew: true, isKept: true, isRenewed: true),
        Situation(testDescription: "written, as it was", kept: hourly, written: hourly, writtenCountsAnew: false, isKept: true),
        Situation(testDescription: "written, its trigger another", kept: hourly, written: daily, writtenCountsAnew: true, isKept: true),
        Situation(testDescription: "written no more", kept: hourly, isRenewed: true),
        Situation(testDescription: "written and skipped", kept: hourly, isSkipped: true, isKept: true),
        Situation(testDescription: "written, its package away", kept: hourly, isAway: true, isKept: true),
        Situation(testDescription: "written again after it was skipped", kept: .some(nil), written: hourly, writtenCountsAnew: true, isKept: true),
        Situation(testDescription: "made, and written now", made: hourly, madeBy: hourly, written: daily, writtenCountsAnew: true, isKept: true, isRenewed: true),
        Situation(testDescription: "made, and written still", made: hourly, kept: daily, written: daily, writtenCountsAnew: false, isKept: true),
        Situation(testDescription: "made, and written no more", made: hourly, kept: daily, madeCountsAnew: true, isRenewed: true),
        Situation(testDescription: "made, and skipped now", made: hourly, kept: daily, isSkipped: true, madeCountsAnew: true, isKept: true, isRenewed: true),
        Situation(testDescription: "made, and skipped still", made: hourly, madeBy: hourly, kept: .some(nil), isSkipped: true, madeCountsAnew: false, isKept: true),
        Situation(testDescription: "made, and written again", made: hourly, madeBy: hourly, kept: .some(nil), written: daily, writtenCountsAnew: true, isKept: true, isRenewed: true),
        Situation(testDescription: "in a file that does not read, and written again", isUnread: true, kept: .some(nil), written: daily, writtenCountsAnew: true, isKept: true, isRenewed: true)
    ]
    
    // MARK: - Initializer
    // MARK: - Test
    @Test("one schedule stands under an id, and counts from when it came to stand", arguments: situations)
    func settles(situation: Situation) throws {
        // Given
        let key: ScheduleKey = "tool:a"
        let before = Date(timeIntervalSince1970: 1_000)
        let now = Date(timeIntervalSince1970: 2_000)
        let made = situation.made.map { trigger in
            [key: MadeSchedule(schedule(trigger), standing: standing(from: before, by: situation.madeBy))]
        }
        let written = DeclaredSchedules(
            situation.written.map { trigger in
                [DeclaredSchedule(schedule: schedule(trigger), file: URL(fileURLWithPath: "/package.toml"), package: "tool")]
            } ?? [],
            skipped: situation.isSkipped ? ["tool:A"] : [],
            packages: situation.isAway ? [] : ["tool"]
        )
        
        // When
        let sut = ScheduleSettlement(
            made: made ?? [:],
            unread: situation.isUnread ? [key] : [],
            written: written,
            kept: situation.kept.map { trigger in [key: standing(from: before, by: trigger)] } ?? [:],
            at: now
        )
        
        // Then
        #expect(countsAnew(sut.made[key], since: now) == situation.madeCountsAnew)
        #expect(countsAnew(sut.written[key], since: now) == situation.writtenCountsAnew)
        #expect((sut.written[key] != nil) == situation.isKept)
        #expect((sut.made[key] != nil) == (situation.made != nil))
        #expect(sut.renewed == (situation.isRenewed ? [key] : []))
    }
    
    // MARK: - Public
    // MARK: - Private
    private func countsAnew(_ standing: ScheduleStanding?, since moment: Date) -> Bool? {
        guard let standing, standing.countsBy != nil else { return nil }
        
        return standing.countsFrom == moment
    }
    
    private func standing(from moment: Date, by trigger: Trigger?) -> ScheduleStanding {
        let standing = ScheduleStanding(from: moment, by: trigger ?? Self.hourly)
        
        return trigger == nil ? standing.givingWay() : standing
    }
    
    private func schedule(_ trigger: Trigger) -> Schedule {
        Schedule(id: "tool:a", workflow: "tool:x.yaml", trigger: trigger)
    }
}
