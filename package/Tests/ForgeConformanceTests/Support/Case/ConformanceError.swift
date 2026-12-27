//
//  ConformanceError.swift
//  ForgeConformanceTests
//
//  Created by JSilver on 12/27/26.
//

/// A case that does not read, or an instance that does not answer at all.
struct ConformanceError: Error, CustomStringConvertible {
    // MARK: - Property
    let description: String
    
    // MARK: - Initializer
    init(_ description: String) {
        self.description = description
    }
    
    // MARK: - Public
    // MARK: - Private
}
