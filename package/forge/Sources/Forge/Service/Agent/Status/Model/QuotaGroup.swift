//
//  QuotaGroup.swift
//  Forge
//
//  Created by JSilver on 12/31/26.
//

import Foundation

/// A pool of models or scope that shares one or more rate-limit windows.
struct QuotaGroup: Sendable, Equatable {
    // MARK: - Property
    let name: String?
    let windows: [QuotaWindowEntry]
    
    // MARK: - Initializer
    init(name: String? = nil, windows: [QuotaWindowEntry]) {
        self.name = name
        self.windows = windows
    }
    
    // MARK: - Public
    // MARK: - Private
}
