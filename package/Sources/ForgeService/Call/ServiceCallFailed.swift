//
//  ServiceCallFailed.swift
//  ForgeService
//
//  Created by JSilver on 12/26/26.
//

/// A `forge service send` that failed. Forge has said why on standard error.
public struct ServiceCallFailed: Error, Equatable {
    // MARK: - Property
    /// What forge exited with.
    public let status: Int32
    
    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}
