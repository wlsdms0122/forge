//
//  Schedule.swift
//  Forge
//
//  Created by JSilver on 8/8/26.
//

import Foundation

struct Schedule: Sendable, Equatable {
    // MARK: - Property
    let id: String
    let workflow: String
    let trigger: Trigger
    let concurrency: ConcurrencyPolicy
    let inputs: [String: JSONValue]?
    let spec: [String: JSONValue]?
    /// The principal that made it, or that changed one an admin made.
    let maker: String
    
    var key: ScheduleKey { ScheduleKey(id) }
    
    /// Whom the policy is asked of as the schedule fires. What is of
    /// whoever runs the instance stands as they do. Any other maker lends it
    /// nothing, since it outlives them.
    var grantee: String { isAdministrators ? maker : Principal.schedule(id) }
    
    /// Whether it is of whoever runs the instance.
    var isAdministrators: Bool { Principal.isAdministrator(maker) }
    
    // MARK: - Initializer
    init(
        id: String,
        workflow: String,
        trigger: Trigger,
        concurrency: ConcurrencyPolicy = .queue,
        inputs: [String: JSONValue]? = nil,
        spec: [String: JSONValue]? = nil,
        maker: String
    ) {
        self.id = id
        self.workflow = workflow
        self.trigger = trigger
        self.concurrency = concurrency
        self.inputs = inputs
        self.spec = spec
        self.maker = maker
    }
    
    // MARK: - Public
    func withID(_ newID: String) -> Schedule {
        Schedule(
            id: newID,
            workflow: workflow,
            trigger: trigger,
            concurrency: concurrency,
            inputs: inputs,
            spec: spec,
            maker: maker
        )
    }
    
    /// With the fields in the place of its own. One that an admin made is of
    /// whoever else changes it, so that what they have it do is asked of the
    /// policy.
    func changed(with fields: ScheduleFields, by principal: String) -> Schedule {
        Schedule(
            id: id,
            workflow: workflow,
            trigger: fields.trigger ?? trigger,
            concurrency: fields.concurrency ?? concurrency,
            inputs: fields.inputs ?? inputs,
            spec: spec,
            maker: isAdministrators && !Principal.isAdministrator(principal) ? principal : maker
        )
    }
    
    // MARK: - Private
}
