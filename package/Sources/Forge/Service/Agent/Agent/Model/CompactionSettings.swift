//
//  CompactionSettings.swift
//  Forge
//
//  Created by JSilver on 12/25/26.
//

import Foundation

/// The sizes a kept conversation is compacted past, and Forge's own compaction.
struct CompactionSettings: Sendable {
    // MARK: - Property
    /// The conversation size, in tokens, past which a session is compacted as
    /// an invoke takes it up; nil compacts at no size.
    let contextLimit: Int?
    /// The size past which a session whose cache has expired is; nil compacts
    /// none for its cache.
    let coldCompactFloor: Int?
    let summary: SummaryCompaction
    
    // MARK: - Initializer
    init(
        contextLimit: Int? = nil,
        coldCompactFloor: Int? = nil,
        summary: SummaryCompaction = SummaryCompaction()
    ) {
        self.contextLimit = contextLimit
        self.coldCompactFloor = coldCompactFloor
        self.summary = summary
    }
    
    // MARK: - Public
    // MARK: - Private
}
