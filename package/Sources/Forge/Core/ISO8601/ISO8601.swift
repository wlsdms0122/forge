//
//  ISO8601.swift
//  Forge
//
//  Created by JSilver on 8/9/26.
//

import Foundation

enum ISO8601 {
    // MARK: - Property
    nonisolated(unsafe) private static let plain: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        
        return formatter
    }()
    
    nonisolated(unsafe) private static let fractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        
        return formatter
    }()
    
    // MARK: - Initializer
    // MARK: - Public
    static func parse(_ text: String) -> Date? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        
        return plain.date(from: trimmed) ?? fractional.date(from: trimmed)
    }
    
    static func string(_ date: Date) -> String {
        plain.string(from: date)
    }
    
    /// To the microsecond, so that the texts of two moments close together
    /// sort as the moments do.
    static func preciseString(_ date: Date) -> String {
        let microseconds = Int((date.timeIntervalSince1970 * 1_000_000).rounded(.down))
        let (seconds, fraction) = microseconds.quotientAndRemainder(dividingBy: 1_000_000)
        let whole = plain.string(from: Date(timeIntervalSince1970: Double(seconds)))
        
        return whole.dropLast() + String(format: ".%06dZ", fraction)
    }
    
    // MARK: - Private
}
