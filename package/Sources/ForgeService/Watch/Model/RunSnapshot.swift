//
//  RunSnapshot.swift
//  ForgeService
//
//  Created by JSilver on 12/28/26.
//

/// The first line of `forge workflow watch`.
struct RunSnapshot: Decodable {
    struct Result: Decodable {
        // MARK: - Property
        let runs: [Run]
        
        // MARK: - Initializer
        // MARK: - Public
        // MARK: - Private
    }
    
    // MARK: - Property
    let result: Result
    
    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}
