//
//  StepSlotProviding.swift
//  Forge
//
//  Created by JSilver on 11/22/26.
//

import Foundation

/// Where a leaf of work takes one of the daemon's step slots for as long as it runs.
protocol StepSlotProviding: Sendable {
    func acquireStepSlot() async throws
    func releaseStepSlot() async
}

extension StepSlotProviding {
    func withStepSlot<T: Sendable>(_ body: () async throws -> T) async throws -> T {
        try await acquireStepSlot()
        
        do {
            let result = try await body()
            
            await releaseStepSlot()
            
            return result
        } catch {
            await releaseStepSlot()
            
            throw error
        }
    }
}
