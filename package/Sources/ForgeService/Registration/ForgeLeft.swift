//
//  ForgeLeft.swift
//  ForgeService
//
//  Created by JSilver on 12/26/26.
//

/// The registration is over: forge refused it, or the daemon is gone. Forge has
/// said which on standard error.
struct ForgeLeft: Error, CustomStringConvertible {
    // MARK: - Property
    let service: String
    
    var description: String { "forge left, and the \(service) with it" }
    
    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}
