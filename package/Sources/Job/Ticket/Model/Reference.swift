//
//  Reference.swift
//  Job
//
//  Created by JSilver on 12/28/26.
//

/// Something outside the ticket to read for the work.
public struct Reference: Codable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case address = "ref"
        case note
    }
    
    // MARK: - Property
    public let address: String
    public internal(set) var note: String?
    
    // MARK: - Initializer
    public init(address: String, note: String? = nil) {
        self.address = address
        self.note = note
    }
    
    // MARK: - Public
    // MARK: - Private
}
