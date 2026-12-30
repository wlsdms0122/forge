//
//  WallClockAlarm.swift
//  Forge
//
//  Created by JSilver on 12/31/26.
//

import Dispatch
import Foundation

/// Rings once the wall clock is at a moment. The time a machine sleeps counts,
/// and a clock that is set to past the moment rings it as well.
final class WallClockAlarm: Sendable {
    // MARK: - Property
    private let source: any DispatchSourceTimer & Sendable
    
    // MARK: - Initializer
    init(_ ring: @escaping @Sendable () -> Void) {
        let source = DispatchSource.makeTimerSource(queue: .global())
        source.setEventHandler(handler: ring)
        source.schedule(wallDeadline: .distantFuture)
        source.activate()
        
        self.source = source
    }
    
    // MARK: - Public
    /// Sets it for the moment, in the place of the one it was set for. It rings
    /// at once for one that has passed.
    func set(for moment: Date) {
        let (seconds, fraction) = modf(moment.timeIntervalSince1970)
        
        source.schedule(wallDeadline: DispatchWallTime(
            timespec: timespec(tv_sec: Int(seconds), tv_nsec: Int(fraction * 1_000_000_000))))
    }
    
    // MARK: - Private
    deinit { source.cancel() }
}
