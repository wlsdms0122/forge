//
//  ProviderProbeErrorCode.swift
//  Forge
//
//  Created by JSilver on 12/31/26.
//

import Foundation

/// The fixed classification of a status probe failure.
enum ProviderProbeErrorCode: String, Sendable, Equatable {
    case timeout
    case failed
    case unreadable
}
