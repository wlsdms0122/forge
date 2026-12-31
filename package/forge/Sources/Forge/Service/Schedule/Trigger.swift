//
//  Trigger.swift
//  Forge
//
//  Created by JSilver on 8/8/26.
//

import Foundation

enum Trigger: Sendable, Equatable {
    case once(fireAt: Date, timezone: NamedTimeZone)
    case every(Interval)
    case at(hour: Int, minute: Int, days: Set<Weekday>, timezone: NamedTimeZone)
    
    /// The last second of the year 9999, the last a wall clock is written for.
    static let lastMoment = Date(timeIntervalSince1970: 253_402_300_799)
    
    var isOneShot: Bool {
        if case .once = self { return true }
        
        return false
    }
    
    /// The fields it is written in, on one line.
    var summary: String {
        switch self {
        case let .every(interval):
            return "every=\(Interval.format(interval.seconds))"
        
        case let .once(fireAt, timezone):
            return "once=\(Self.formatWallClock(fireAt, timezone: timezone))  timezone=\(timezone.name)"
        
        case let .at(hour, minute, days, timezone):
            let named = Weekday.allCases.filter { day in days.contains(day) }.map(\.rawValue)
            
            return "at=\(String(format: "%02d:%02d", hour, minute))"
                + (named.isEmpty ? "" : "  days=\(named.joined(separator: ","))")
                + "  timezone=\(timezone.name)"
        }
    }
    
    // The slot after the last one fired, or the first where none has. A slot
    // that passed before the schedule was enabled is none of its slots.
    func nextFire(after lastFired: Date?, created: Date, enabledAt: Date?) -> Date? {
        if let enabledAt { return advance(after: max(lastFired ?? enabledAt, enabledAt)) }
        if let lastFired { return advance(after: lastFired) }

        return firstFire(created: created)
    }

    func firstFire(created: Date) -> Date? {
        switch self {
        case .once:
            return advance(after: .distantPast)

        case .every, .at:
            return advance(after: created)
        }
    }
    
    func advance(after moment: Date) -> Date? {
        switch self {
        case .once(let fireAt, _):
            return moment < fireAt ? fireAt : nil
        
        case .every(let interval):
            return moment.addingTimeInterval(Double(interval.seconds))
        
        case .at(let hour, let minute, let days, let timezone):
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = timezone.timeZone
            
            var components = DateComponents()
            components.hour = hour
            components.minute = minute
            components.second = 0
            
            var cursor = moment
            
            for _ in 0..<8 {
                guard
                    let next = calendar.nextDate(
                        after: cursor,
                        matching: components,
                        matchingPolicy: .nextTime
                    )
                else {
                    return nil
                }
                
                let weekday = Weekday(
                    calendarWeekday: calendar.component(.weekday, from: next)
                )
                
                if days.isEmpty || (weekday.map { day in days.contains(day) } ?? false) {
                    return next
                }
                
                cursor = next
            }
            
            return nil
        }
    }
}

extension Trigger: Codable {
    enum CodingKeys: String, CodingKey, CaseIterable {
        case once
        case every
        case at
        case days
        case timezone
    }
    
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let present = [CodingKeys.once, .every, .at].filter { key in container.contains(key) }
        
        guard present.count == 1 else {
            throw DecodingError.dataCorrupted(
                .init(
                    codingPath: container.codingPath,
                    debugDescription: "trigger requires exactly one of 'once' / 'every' / 'at'"
                        + " (got \(present.count))"
                )
            )
        }
        
        if container.contains(.every) {
            guard !container.contains(.timezone), !container.contains(.days) else {
                throw DecodingError.dataCorrupted(
                    .init(
                        codingPath: container.codingPath,
                        debugDescription: "'every' is timezone-agnostic and takes no 'days'"
                            + " — drop 'timezone'/'days'"
                    )
                )
            }
            
            self = .every(try container.decode(Interval.self, forKey: .every))
            
            return
        }
        
        if container.contains(.once) {
            guard !container.contains(.days) else {
                throw DecodingError.dataCorrupted(
                    .init(
                        codingPath: container.codingPath,
                        debugDescription: "'once' takes no 'days' (one-shot) — drop 'days'"
                    )
                )
            }
            
            let raw = try container.decode(String.self, forKey: .once)
            let timezone = try Self.decodeTimezone(container, context: "once")
            
            guard let date = Self.parseWallClock(raw, timezone: timezone) else {
                throw DecodingError.dataCorrupted(
                    .init(
                        codingPath: container.codingPath + [CodingKeys.once],
                        debugDescription: "once must be 'yyyy-MM-dd HH:mm:ss': '\(raw)'"
                    )
                )
            }
            
            self = .once(fireAt: date, timezone: timezone)
            
            return
        }
        
        let raw = try container.decode(String.self, forKey: .at)
        
        guard let (hour, minute) = Self.parseHHmm(raw) else {
            throw DecodingError.dataCorrupted(
                .init(
                    codingPath: container.codingPath + [CodingKeys.at],
                    debugDescription: "at must be 'HH:mm' (24h): '\(raw)'"
                )
            )
        }
        
        let timezone = try Self.decodeTimezone(container, context: "at")
        var days: Set<Weekday> = []
        
        if let list = try container.decodeIfPresent([String].self, forKey: .days) {
            guard !list.isEmpty else {
                throw DecodingError.dataCorrupted(
                    .init(
                        codingPath: container.codingPath + [CodingKeys.days],
                        debugDescription: "days must be non-empty when present"
                            + " (omit for every day)"
                    )
                )
            }
            
            for raw in list {
                guard let day = Weekday(rawValue: raw.lowercased()) else {
                    throw DecodingError.dataCorrupted(
                        .init(
                            codingPath: container.codingPath + [CodingKeys.days],
                            debugDescription: "unknown weekday '\(raw)'"
                                + " — use mon/tue/wed/thu/fri/sat/sun"
                        )
                    )
                }
                
                days.insert(day)
            }
        }
        
        self = .at(hour: hour, minute: minute, days: days, timezone: timezone)
    }
    
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        
        switch self {
        case .every(let interval):
            try container.encode(interval, forKey: .every)
        
        case .once(let fireAt, let timezone):
            try container.encode(
                Self.formatWallClock(fireAt, timezone: timezone),
                forKey: .once
            )
            try container.encode(timezone.name, forKey: .timezone)
        
        case .at(let hour, let minute, let days, let timezone):
            try container.encode(String(format: "%02d:%02d", hour, minute), forKey: .at)
            
            if !days.isEmpty {
                try container.encode(
                    Weekday.allCases.filter { day in days.contains(day) },
                    forKey: .days
                )
            }
            
            try container.encode(timezone.name, forKey: .timezone)
        }
    }
    
    private static func decodeTimezone(
        _ container: KeyedDecodingContainer<CodingKeys>,
        context: String
    ) throws -> NamedTimeZone {
        guard container.contains(.timezone) else {
            throw DecodingError.dataCorrupted(
                .init(
                    codingPath: container.codingPath,
                    debugDescription: "\(context) requires 'timezone' (e.g. 'Asia/Seoul')"
                )
            )
        }
        
        let identifier = try container.decode(String.self, forKey: .timezone)
        
        guard let timezone = NamedTimeZone(identifier) else {
            throw DecodingError.dataCorrupted(
                .init(
                    codingPath: container.codingPath + [CodingKeys.timezone],
                    debugDescription: "\(context): unknown timezone identifier '\(identifier)'"
                )
            )
        }
        
        return timezone
    }
}

extension Trigger {
    static func parseWallClock(_ text: String, timezone: NamedTimeZone) -> Date? {
        guard text.wholeMatch(of: /[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}/) != nil else {
            return nil
        }
        
        return wallClockFormatter(timezone).date(from: text)
    }
    
    static func formatWallClock(_ date: Date, timezone: NamedTimeZone) -> String {
        wallClockFormatter(timezone).string(from: date)
    }
    
    static func parseHHmm(_ text: String) -> (Int, Int)? {
        guard
            let match = text.wholeMatch(of: /([0-9]{2}):([0-9]{2})/),
            let hour = Int(match.1),
            let minute = Int(match.2),
            (0..<24).contains(hour),
            (0..<60).contains(minute)
        else {
            return nil
        }
        
        return (hour, minute)
    }
    
    private static func wallClockFormatter(_ timezone: NamedTimeZone) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timezone.timeZone
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        formatter.isLenient = false
        
        return formatter
    }
}

extension Trigger {
    /// The trigger the fields give, as a request and a table write them alike.
    init(reading fields: [String: JSONValue], now: Date = Date()) throws(ScheduleDeclarationError) {
        do {
            self = try JSONDecoder().decode(
                Trigger.self,
                from: try JSONEncoder().encode(JSONValue.object(fields))
            )
        } catch {
            throw ScheduleDeclarationError(Self.friendlyDecodingError(error, root: "trigger"))
        }
        
        if case let .every(interval) = self,
            now.addingTimeInterval(Double(interval.seconds)) > Trigger.lastMoment {
            throw ScheduleDeclarationError("'every' reaches past the year 9999: '\(Interval.format(interval.seconds))'")
        }
    }
    
    private static func friendlyDecodingError(_ error: Error, root: String) -> String {
        guard let decodingError = error as? DecodingError else { return "\(error)" }
        
        func location(_ context: DecodingError.Context) -> String {
            var path = root
            
            for key in context.codingPath {
                if let index = key.intValue {
                    path += "[\(index)]"
                } else {
                    path += ".\(key.stringValue)"
                }
            }
            
            return path
        }
        
        func jsonType(_ type: Any.Type) -> String {
            let name = String(describing: type)
            
            if name.contains("Dictionary") { return "object" }
            if name.contains("Array") { return "array" }
            if name.contains("String") { return "string" }
            if name.contains("Bool") { return "boolean" }
            if name.contains("Int") || name.contains("Double") || name.contains("Float") {
                return "number"
            }
            
            return name
        }
        
        switch decodingError {
        case let .keyNotFound(key, context):
            return "\(location(context)): missing required key '\(key.stringValue)'"
        
        case let .typeMismatch(type, context):
            return "\(location(context)): expected \(jsonType(type))"
        
        case let .valueNotFound(type, context):
            return "\(location(context)): value missing (expected \(jsonType(type)))"
        
        case let .dataCorrupted(context):
            let at = context.codingPath.isEmpty ? root : location(context)
            var message = context.debugDescription
            
            if let underlying = context.underlyingError {
                let detail = "\(underlying)".trimmingCharacters(in: .whitespacesAndNewlines)
                
                if !detail.isEmpty { message += ": \(detail)" }
            }
            
            return "\(at): \(message)"
        
        @unknown default:
            return "\(error)"
        }
    }
}
