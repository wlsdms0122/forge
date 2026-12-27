//
//  TicketReference.swift
//  JobCLI
//
//  Created by JSilver on 12/28/26.
//

import ForgeService
import Job

/// The one ticket a request is about.
struct TicketReference: Codable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey, CaseIterable {
        case id
    }
    
    // MARK: - Property
    let id: TicketID
    
    // MARK: - Initializer
    init(id: TicketID) {
        self.id = id
    }
    
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(knowing: CodingKeys.self)
        
        self.id = try container.decode(TicketID.self, forKey: .id)
    }
    
    // MARK: - Public
    // MARK: - Private
}
