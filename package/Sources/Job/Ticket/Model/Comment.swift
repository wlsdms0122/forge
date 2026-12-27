//
//  Comment.swift
//  Job
//
//  Created by JSilver on 12/28/26.
//

import Foundation

public struct Comment: Codable, Equatable, Sendable {
    // MARK: - Property
    public let ts: Date
    public let by: Author
    public let note: String
    
    // MARK: - Initializer
    // MARK: - Public
    // MARK: - Private
}
