//
//  FreeStepSlot.swift
//  ForgeTests
//
//  Created by JSilver on 11/22/26.
//

import Foundation
@testable import Forge

// Step slots without a limit: every request is granted at once.
struct FreeStepSlot: StepSlotProviding {
    // MARK: - Property
    // MARK: - Initializer
    // MARK: - Public
    func acquireStepSlot() async throws {}

    func releaseStepSlot() async {}

    // MARK: - Private
}
