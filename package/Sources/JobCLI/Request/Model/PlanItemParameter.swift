//
//  PlanItemParameter.swift
//  JobCLI
//
//  Created by JSilver on 12/28/26.
//

import ForgeService
import Job

/// An item of a new plan as a request writes it: a text is one without a status.
struct PlanItemParameter: Codable {
    private enum CodingKeys: String, CodingKey, CaseIterable {
        case id
        case description = "desc"
        case status
    }
    
    // MARK: - Property
    let value: PlanItemDraft
    
    // MARK: - Initializer
    init(_ value: PlanItemDraft) {
        self.value = value
    }
    
    init(from decoder: any Decoder) throws {
        if let description = try? decoder.singleValueContainer().decode(String.self) {
            self.value = PlanItemDraft(description: description)
            
            return
        }
        
        let container = try decoder.container(knowing: CodingKeys.self)
        
        self.value = PlanItemDraft(
            id: try container.decodeIfPresent(Int.self, forKey: .id),
            description: try container.decode(String.self, forKey: .description),
            status: try container.decodeIfPresent(Status.self, forKey: .status)
        )
    }
    
    // MARK: - Public
    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        
        try container.encodeIfPresent(value.id, forKey: .id)
        try container.encode(value.description, forKey: .description)
        try container.encodeIfPresent(value.status, forKey: .status)
    }
    
    // MARK: - Private
}
