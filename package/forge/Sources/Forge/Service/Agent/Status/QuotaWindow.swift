//
//  QuotaWindow.swift
//  Forge
//
//  Created by JSilver on 12/31/26.
//

import Foundation

/// Normalizes backend-specific quota window names into duration labels and
/// orders windows shortest first.
enum QuotaWindow {
    // MARK: - Property
    private static let named: [String: String] = [
        "five_hour": "5h",
        "seven_day": "7d",
        "weekly": "7d",
        "daily": "1d",
        "hourly": "1h"
    ]
    
    private static let unitSeconds: [Character: Int] = [
        "s": 1,
        "m": 60,
        "h": 3_600,
        "d": 86_400
    ]
    
    // MARK: - Initializer
    // MARK: - Public
    /// Returns a canonical duration label (`5h`, `7d`, ...) for known names,
    /// leaving unmapped backend labels unchanged.
    static func normalize(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        
        if let mapped = named[trimmed] { return mapped }
        
        return trimmed
    }
    
    /// Formats a positive duration in minutes using the largest evenly dividing unit.
    static func duration(minutes: Int) -> String {
        guard minutes > 0 else { return "\(minutes)m" }
        
        if minutes % 1_440 == 0 { return "\(minutes / 1_440)d" }
        if minutes % 60 == 0 { return "\(minutes / 60)h" }
        
        return "\(minutes)m"
    }
    
    /// Length in seconds for a duration label (`5h`, `7d`, ...), or nil when unparsed.
    static func durationSeconds(of label: String) -> Int? {
        guard
            label.count >= 2,
            let unit = label.last,
            let multiplier = unitSeconds[unit],
            let count = Int(label.dropLast()),
            count > 0
        else {
            return nil
        }
        
        let (seconds, overflow) = count.multipliedReportingOverflow(by: multiplier)
        
        return overflow ? nil : seconds
    }
    
    /// Orders duration labels from shortest to longest, placing non-duration labels after in lexical order.
    static func isShorter(_ left: String, _ right: String) -> Bool {
        switch (durationSeconds(of: left), durationSeconds(of: right)) {
        case let (leftSeconds?, rightSeconds?) where leftSeconds != rightSeconds:
            return leftSeconds < rightSeconds
        
        case (_?, nil):
            return true
        
        case (nil, _?):
            return false
        
        default:
            return left < right
        }
    }
    
    // MARK: - Private
}
