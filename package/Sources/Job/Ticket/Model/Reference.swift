//
//  Reference.swift
//  Job
//
//  Created by JSilver on 12/28/26.
//

/// Something outside the ticket to read for the work.
public struct Reference: Codable, Equatable, Sendable {
    // MARK: - Property
    public let ref: String
    public internal(set) var note: String?
    
    // MARK: - Initializer
    public init(ref: String, note: String? = nil) {
        self.ref = ref
        self.note = note
    }
    
    // MARK: - Public
    // MARK: - Private
}
