//
//  StreamAnswer.swift
//  Forge
//
//  Created by JSilver on 12/24/26.
//

import Foundation

// One `result` of a claude turn. A turn has another once work it left in the
// background is over.
struct StreamAnswer: Sendable, Equatable {
    // MARK: - Property
    let text: String
    let isError: Bool

    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}
