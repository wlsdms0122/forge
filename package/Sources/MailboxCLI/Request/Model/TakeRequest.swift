//
//  TakeRequest.swift
//  MailboxCLI
//
//  Created by JSilver on 12/26/26.
//

import ForgeService

struct TakeRequest: Codable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey, CaseIterable {
        case name
    }
    
    // MARK: - Property
    /// The name whose letters to take.
    let name: String
    
    // MARK: - Initializer
    init(name: String) {
        self.name = name
    }
    
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(knowing: CodingKeys.self)
        
        self.name = try container.decode(String.self, forKey: .name)
    }
    
    // MARK: - Public
    // MARK: - Private
}
