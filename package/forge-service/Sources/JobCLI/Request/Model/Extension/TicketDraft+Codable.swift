//
//  TicketDraft+Codable.swift
//  JobCLI
//
//  Created by JSilver on 12/28/26.
//

import ForgeService
import Job

extension TicketDraft: Codable {
    private enum CodingKeys: String, CodingKey, CaseIterable {
        case id
        case title
        case status
        case brief
        case references = "refs"
        case plan
        case parentJob = "parent_job"
    }
    
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(knowing: CodingKeys.self)
        
        self.init(
            id: try container.decodeIfPresent(TicketID.self, forKey: .id),
            title: try container.decode(String.self, forKey: .title),
            status: try container.decodeIfPresent(Status.self, forKey: .status),
            brief: try container.decodeIfPresent(String.self, forKey: .brief) ?? "",
            references: try container.decodeIfPresent([ReferenceParameter].self, forKey: .references)?.map(\.value) ?? [],
            plan: try container.decodeIfPresent([PlanItemParameter].self, forKey: .plan)?.map(\.value) ?? [],
            parentJob: try container.decodeIfPresent(TicketID.self, forKey: .parentJob)
        )
    }
    
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        
        try container.encodeIfPresent(id, forKey: .id)
        try container.encode(title, forKey: .title)
        try container.encodeIfPresent(status, forKey: .status)
        try container.encode(brief, forKey: .brief)
        try container.encode(references, forKey: .references)
        try container.encode(plan.map(PlanItemParameter.init), forKey: .plan)
        try container.encodeIfPresent(parentJob, forKey: .parentJob)
    }
}
