//
//  ScheduleSettlement.swift
//  Forge
//
//  Created by JSilver on 12/31/26.
//

import Foundation

/// Which schedule stands under each id, of those that were made and those that
/// are written, and since when it counts.
struct ScheduleSettlement: Equatable {
    // MARK: - Property
    /// What is kept from here of each that was made.
    let made: [ScheduleKey: ScheduleStanding]
    /// What is kept from here of each that is written or may be again.
    let written: [ScheduleKey: ScheduleStanding]
    /// Those under which what fired until now was of another schedule than
    /// fires from here.
    let renewed: Set<ScheduleKey>
    
    // MARK: - Initializer
    /// `unread` are those whose file does not read, and `kept` is what was kept
    /// of the written ones until now.
    init(
        made: [ScheduleKey: MadeSchedule],
        unread: Set<ScheduleKey>,
        written: DeclaredSchedules,
        kept: [ScheduleKey: ScheduleStanding],
        at moment: Date
    ) {
        let triggers = Dictionary(
            uniqueKeysWithValues: written.schedules.map { one in (one.schedule.key, one.schedule.trigger) }
        )
        var next = kept
            .filter { key, _ in triggers[key] != nil || written.mayReturn(key) }
            .mapValues { standing in standing.givingWay() }
        
        for (key, trigger) in triggers {
            next[key] = kept[key]?.counting(by: trigger, at: moment) ?? ScheduleStanding(from: moment, by: trigger)
        }
        
        let stood = Set(kept.filter { _, standing in standing.countsBy != nil }.keys)
        let changedHands = stood.symmetricDifference(triggers.keys)
            .intersection(unread.union(made.keys))
        
        self.made = Dictionary(uniqueKeysWithValues: made.map { key, one in
            (
                key,
                triggers[key] == nil
                    ? one.standing.counting(by: one.schedule.trigger, at: moment)
                    : one.standing.givingWay()
            )
        })
        self.written = next
        self.renewed = Set(kept.keys).symmetricDifference(next.keys).union(changedHands)
    }
    
    // MARK: - Public
    // MARK: - Private
}
