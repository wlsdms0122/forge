//
//  ScheduleDeclarationError.swift
//  Forge
//
//  Created by JSilver on 12/30/26.
//

import Foundation

/// Why what is written gives no schedule, though it reads.
struct ScheduleDeclarationError: ForgeError {
    // MARK: - Property
    let message: String
    
    // MARK: - Initializer
    init(_ message: String) {
        self.message = message
    }
    
    // MARK: - Public
    // MARK: - Private
}
