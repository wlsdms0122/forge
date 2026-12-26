//
//  NamedTimeZone.swift
//  Forge
//
//  Created by JSilver on 2026-12-27.
//

import Foundation

/// A time zone under the name it was written with. `TimeZone` goes by a name
/// of its own choice where a zone has several.
struct NamedTimeZone: Sendable, Equatable {
    // MARK: - Property
    static let utc = NamedTimeZone(name: "UTC", timeZone: .gmt)
    
    let name: String
    let timeZone: TimeZone
    
    // MARK: - Initializer
    init?(_ name: String) {
        guard let timeZone = TimeZone(identifier: name) else { return nil }
        
        self.name = name
        self.timeZone = timeZone
    }
    
    private init(name: String, timeZone: TimeZone) {
        self.name = name
        self.timeZone = timeZone
    }
    
    // MARK: - Public
    // MARK: - Private
}
