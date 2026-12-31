//
//  ScheduleFields+RPCObject.swift
//  Forge
//
//  Created by JSilver on 12/31/26.
//

import Foundation

extension ScheduleFields {
    // MARK: - Initializer
    /// The fields of the request as of now: `after` is a time from then, and a
    /// `once` lies ahead of it.
    init(reading request: RPCObject, now: Date) throws {
        self.init(
            trigger: try Self.trigger(of: request, now: now),
            concurrency: try request.string("concurrency").map { raw in
                guard let policy = ConcurrencyPolicy(rawValue: raw) else {
                    throw ProtocolError("\(request.context): concurrency must be one of queue|skip|replace: '\(raw)'")
                }
                
                return policy
            },
            inputs: try request.object("inputs")
        )
    }
    
    // MARK: - Private
    private static func trigger(of request: RPCObject, now: Date) throws -> Trigger? {
        let fields = Trigger.CodingKeys.allCases.reduce(into: [String: JSONValue]()) { fields, key in
            guard let value = request[key.stringValue], value.stringValue != "" else { return }
            
            fields[key.stringValue] = value
        }
        
        if let after = try request.text("after") {
            guard fields.isEmpty else {
                throw ProtocolError(
                    "\(request.context): 'after' is a fire time relative to now and takes no"
                        + " 'once', 'every', 'at', 'days' or 'timezone'"
                )
            }
            
            let seconds: Int
            
            do {
                seconds = try Interval.parse(after)
            } catch {
                throw ProtocolError(
                    "\(request.context): 'after' must be a duration like"
                        + " 30s / 5m / 1h / 2d (compound 1h30m): '\(after)'"
                )
            }
            
            let fireAt = now.addingTimeInterval(Double(seconds))
            
            guard fireAt <= Trigger.lastMoment else {
                throw ProtocolError("\(request.context): 'after' reaches past the year 9999: '\(after)'")
            }
            
            return .once(fireAt: fireAt, timezone: .utc)
        }
        
        guard !fields.isEmpty else { return nil }
        
        let trigger: Trigger
        
        do {
            trigger = try Trigger(reading: fields, now: now)
        } catch {
            throw ProtocolError("\(request.context): \(error.message)")
        }
        
        if case let .once(fireAt, timezone) = trigger, fireAt <= now {
            let time = Trigger.formatWallClock(fireAt, timezone: timezone)
            
            throw ProtocolError("\(request.context): fire time must be in the future (\(time) \(timezone.name))")
        }
        
        return trigger
    }
}
