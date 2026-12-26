//
//  Handout.swift
//  Handover
//
//  Created by JSilver on 12/27/26.
//

/// What one call was given of what waited under a name.
public struct Handout<Item: Sendable>: Sendable {
    // MARK: - Property
    let call: String
    
    public let name: String
    public let items: [Item]
    
    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}
