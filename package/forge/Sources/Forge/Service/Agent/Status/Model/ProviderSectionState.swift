//
//  ProviderSectionState.swift
//  Forge
//
//  Created by JSilver on 12/31/26.
//

import Foundation

/// Whether a status section is known, not yet observed, or unsupported by the backend.
enum ProviderSectionState: String, Sendable, Equatable {
    case known
    case unknown
    case unsupported
}
