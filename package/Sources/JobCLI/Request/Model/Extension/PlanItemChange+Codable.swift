//
//  PlanItemChange+Codable.swift
//  JobCLI
//
//  Created by JSilver on 12/28/26.
//

import ForgeService
import Job

extension PlanItemChange: Codable {
    private enum CodingKeys: String, CodingKey, CaseIterable {
        case id
        case desc
        case status
    }
    
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(knowing: CodingKeys.self)
        
        self.init(
            id: try container.decode(Int.self, forKey: .id),
            desc: try container.decodeIfPresent(String.self, forKey: .desc),
            status: try container.decodeIfPresent(Status.self, forKey: .status)
        )
    }
    
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        
        try container.encode(id, forKey: .id)
        try container.encodeIfPresent(desc, forKey: .desc)
        try container.encodeIfPresent(status, forKey: .status)
    }
}
