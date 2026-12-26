//
//  Origin.swift
//  ForgeService
//
//  Created by JSilver on 12/26/26.
//

/// What started the run a call came from.
public struct Origin: Decodable, Equatable, Sendable {
    // MARK: - Property
    public let kind: String
    public let id: String?
    
    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}
