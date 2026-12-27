//
//  TicketChange+Codable.swift
//  JobCLI
//
//  Created by JSilver on 12/28/26.
//

import ForgeService
import Job

extension TicketChange: Codable {
    private enum CodingKeys: String, CodingKey, CaseIterable {
        case id
        case note
        case brief
        case reference = "ref"
        case item
        case status
    }
    
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(knowing: CodingKeys.self)
        
        self.init(
            id: try container.decode(TicketID.self, forKey: .id),
            note: try container.decodeIfPresent(String.self, forKey: .note),
            brief: try container.decodeIfPresent(String.self, forKey: .brief),
            reference: try container.decodeIfPresent(ReferenceParameter.self, forKey: .reference)?.value,
            item: try container.decodeIfPresent(PlanItemChange.self, forKey: .item),
            status: try container.decodeIfPresent(Status.self, forKey: .status)
        )
    }
    
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        
        try container.encode(id, forKey: .id)
        try container.encodeIfPresent(note, forKey: .note)
        try container.encodeIfPresent(brief, forKey: .brief)
        try container.encodeIfPresent(reference, forKey: .reference)
        try container.encodeIfPresent(item, forKey: .item)
        try container.encodeIfPresent(status, forKey: .status)
    }
}
