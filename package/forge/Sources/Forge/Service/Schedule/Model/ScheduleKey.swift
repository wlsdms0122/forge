//
//  ScheduleKey.swift
//  Forge
//
//  Created by JSilver on 12/31/26.
//

import Foundation

/// What a schedule is kept under. The ids that are one id have one key: those
/// that differ in nothing but the case of letters, the name of a package in
/// front aside, which is told apart as it is written.
struct ScheduleKey: Sendable, Hashable {
    // MARK: - Property
    let text: String
    
    // MARK: - Initializer
    init(_ id: String) {
        self.text = PackageAddress(id).map { address in "\(address.name):\(address.path.lowercased())" }
            ?? id.lowercased()
    }
    
    // MARK: - Public
    // MARK: - Private
}
