//
//  ScheduleFields.swift
//  Forge
//
//  Created by JSilver on 12/31/26.
//

import Foundation

/// What a request gives of a schedule beside what that starts. What it leaves
/// out is nil.
struct ScheduleFields: Sendable, Equatable {
    // MARK: - Property
    let trigger: Trigger?
    let concurrency: ConcurrencyPolicy?
    let inputs: [String: JSONValue]?
    
    var isEmpty: Bool { trigger == nil && concurrency == nil && inputs == nil }
    
    // MARK: - Initializer
    init(trigger: Trigger? = nil, concurrency: ConcurrencyPolicy? = nil, inputs: [String: JSONValue]? = nil) {
        self.trigger = trigger
        self.concurrency = concurrency
        self.inputs = inputs
    }
    
    // MARK: - Public
    // MARK: - Private
}
