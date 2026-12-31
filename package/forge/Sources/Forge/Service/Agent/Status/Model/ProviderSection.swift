//
//  ProviderSection.swift
//  Forge
//
//  Created by JSilver on 12/31/26.
//

import Foundation

/// The state of one status section on a provider: whether the backend supports
/// it, the last known value, and any error from the most recent probe.
struct ProviderSection<Value: Sendable & Equatable>: Sendable, Equatable {
    // MARK: - Property
    let isSupported: Bool
    var value: Value?
    var error: ProviderProbeFailure?
    
    var state: ProviderSectionState {
        guard isSupported else { return .unsupported }
        
        return value != nil ? .known : .unknown
    }
    
    // MARK: - Initializer
    init(
        isSupported: Bool,
        value: Value? = nil,
        error: ProviderProbeFailure? = nil
    ) {
        self.isSupported = isSupported
        self.value = value
        self.error = error
    }
    
    // MARK: - Public
    static var unsupported: Self {
        Self(isSupported: false)
    }
    
    static func supported(
        value: Value? = nil,
        error: ProviderProbeFailure? = nil
    ) -> Self {
        Self(isSupported: true, value: value, error: error)
    }
    
    // MARK: - Private
}
