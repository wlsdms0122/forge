//
//  Schedule.swift
//  Forge
//
//  Created by JSilver on 8/8/26.
//

import Foundation

struct Schedule: Sendable, Codable, Equatable {
    private enum CodingKeys: String, CodingKey, CaseIterable {
        case id
        case workflow
        case concurrency
        case inputs
        case spec
        case maker
    }
    
    // MARK: - Property
    let id: String
    let workflow: String
    let trigger: Trigger
    let concurrency: ConcurrencyPolicy
    let enabled: Bool
    let inputs: [String: JSONValue]?
    let spec: [String: JSONValue]?
    /// The principal that made it, or nil where it was made before that was kept.
    let maker: String?
    
    /// Whom the policy is asked of as the schedule fires. What whoever runs the
    /// instance made stands as they do. Any other maker lends it nothing, since
    /// it outlives them.
    var grantee: String {
        guard let maker, Principal.isAdministrator(maker) else { return Principal.schedule(id) }
        
        return maker
    }
    
    /// Whether whoever runs the instance made it.
    var isAdministrators: Bool { maker.map(Principal.isAdministrator) ?? false }
    
    // MARK: - Initializer
    init(
        id: String,
        workflow: String,
        trigger: Trigger,
        concurrency: ConcurrencyPolicy = .queue,
        enabled: Bool = true,
        inputs: [String: JSONValue]? = nil,
        spec: [String: JSONValue]? = nil,
        maker: String? = nil
    ) {
        self.id = id
        self.workflow = workflow
        self.trigger = trigger
        self.concurrency = concurrency
        self.enabled = enabled
        self.inputs = inputs
        self.spec = spec
        self.maker = maker
    }
    
    init(from decoder: Decoder) throws {
        try SpecGate.rejectUnknownKeys(
            in: decoder,
            known: CodingKeys.self,
            extra: Trigger.CodingKeys.allCases.map(\.stringValue),
            context: "schedule"
        )
        
        let container = try decoder.container(keyedBy: CodingKeys.self)
        
        self.id = try container.decodeIfPresent(String.self, forKey: .id) ?? ""
        self.spec = try container.decodeIfPresent([String: JSONValue].self, forKey: .spec)
        
        // A schedule runs a workflow by its path or an inline spec, which runs as
        // the inline sigil, so a file writes one of the two.
        if spec == nil {
            self.workflow = try container.decode(String.self, forKey: .workflow)
        } else {
            guard !container.contains(.workflow) else {
                throw DecodingError.dataCorrupted(
                    .init(
                        codingPath: container.codingPath + [CodingKeys.workflow],
                        debugDescription: "'workflow' and 'spec' are mutually exclusive; write only one"
                    )
                )
            }
            
            self.workflow = Workflow.inlineSigil
        }
        
        self.trigger = try Trigger(from: decoder)
        self.concurrency = try container.decodeIfPresent(
            ConcurrencyPolicy.self,
            forKey: .concurrency
        ) ?? .queue
        self.enabled = false
        self.inputs = try container.decodeIfPresent([String: JSONValue].self, forKey: .inputs)
        self.maker = try container.decodeIfPresent(String.self, forKey: .maker)
    }
    
    // MARK: - Public
    func withEnabled(_ enabled: Bool) -> Schedule {
        Schedule(
            id: id,
            workflow: workflow,
            trigger: trigger,
            concurrency: concurrency,
            enabled: enabled,
            inputs: inputs,
            spec: spec,
            maker: maker
        )
    }
    
    func withID(_ newID: String) -> Schedule {
        Schedule(
            id: newID,
            workflow: workflow,
            trigger: trigger,
            concurrency: concurrency,
            enabled: enabled,
            inputs: inputs,
            spec: spec,
            maker: maker
        )
    }
    
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        
        try container.encode(id, forKey: .id)
        if spec == nil { try container.encode(workflow, forKey: .workflow) }

        try trigger.encode(to: encoder)
        
        if concurrency != .queue { try container.encode(concurrency, forKey: .concurrency) }
        
        try container.encodeIfPresent(inputs, forKey: .inputs)
        try container.encodeIfPresent(spec, forKey: .spec)
        try container.encodeIfPresent(maker, forKey: .maker)
    }
    
    // MARK: - Private
}
