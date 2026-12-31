//
//  MadeSchedule.swift
//  Forge
//
//  Created by JSilver on 12/31/26.
//

import Foundation

/// A schedule that was made, as its file holds it.
struct MadeSchedule: Sendable, Equatable, Codable {
    private enum CodingKeys: String, CodingKey, CaseIterable {
        case id
        case workflow
        case concurrency
        case inputs
        case spec
        case maker
    }
    
    // MARK: - Property
    let schedule: Schedule
    var standing: ScheduleStanding
    
    // MARK: - Initializer
    init(_ schedule: Schedule, standing: ScheduleStanding) {
        self.schedule = schedule
        self.standing = standing
    }
    
    init(from decoder: Decoder) throws {
        try SpecGate.rejectUnknownKeys(
            in: decoder,
            known: CodingKeys.self,
            extra: Trigger.CodingKeys.allCases.map(\.stringValue)
                + ScheduleStanding.CodingKeys.allCases.map(\.stringValue),
            context: "schedule"
        )
        
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let spec = try container.decodeIfPresent([String: JSONValue].self, forKey: .spec)
        let workflow: String
        
        // A schedule runs a workflow by its path or an inline spec, which runs as
        // the inline sigil, so a file writes one of the two.
        if spec == nil {
            workflow = try container.decode(String.self, forKey: .workflow)
        } else {
            guard !container.contains(.workflow) else {
                throw DecodingError.dataCorrupted(
                    .init(
                        codingPath: container.codingPath + [CodingKeys.workflow],
                        debugDescription: "'workflow' and 'spec' are mutually exclusive; write only one"
                    )
                )
            }
            
            workflow = Workflow.inlineSigil
        }
        
        self.schedule = Schedule(
            id: try container.decodeIfPresent(String.self, forKey: .id) ?? "",
            workflow: workflow,
            trigger: try Trigger(from: decoder),
            concurrency: try container.decodeIfPresent(ConcurrencyPolicy.self, forKey: .concurrency) ?? .queue,
            inputs: try container.decodeIfPresent([String: JSONValue].self, forKey: .inputs),
            spec: spec,
            maker: try container.decode(String.self, forKey: .maker)
        )
        self.standing = try ScheduleStanding(from: decoder)
    }
    
    // MARK: - Public
    /// The path of its file is its id, so the file holds none.
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        
        if schedule.spec == nil { try container.encode(schedule.workflow, forKey: .workflow) }
        
        try schedule.trigger.encode(to: encoder)
        
        if schedule.concurrency != .queue { try container.encode(schedule.concurrency, forKey: .concurrency) }
        
        try container.encodeIfPresent(schedule.inputs, forKey: .inputs)
        try container.encodeIfPresent(schedule.spec, forKey: .spec)
        try container.encode(schedule.maker, forKey: .maker)
        try standing.encode(to: encoder)
    }
    
    // MARK: - Private
}
