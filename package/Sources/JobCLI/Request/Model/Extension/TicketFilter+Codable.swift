//
//  TicketFilter+Codable.swift
//  JobCLI
//
//  Created by JSilver on 12/28/26.
//

import ForgeService
import Job

extension TicketFilter: Codable {
    private enum CodingKeys: String, CodingKey, CaseIterable {
        case status
        case address = "ref"
        case parentJob = "parent_job"
    }
    
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(knowing: CodingKeys.self)
        
        self.init(
            status: try container.decodeIfPresent(Status.self, forKey: .status),
            address: try container.decodeIfPresent(String.self, forKey: .address),
            parentJob: try container.decodeIfPresent(TicketID.self, forKey: .parentJob)
        )
    }
    
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        
        try container.encodeIfPresent(status, forKey: .status)
        try container.encodeIfPresent(address, forKey: .address)
        try container.encodeIfPresent(parentJob, forKey: .parentJob)
    }
}
