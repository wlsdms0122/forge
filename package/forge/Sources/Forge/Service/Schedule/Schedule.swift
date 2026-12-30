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
    /// The principal that made it.
    let maker: String
    
    var key: ScheduleKey { ScheduleKey(id) }
    
    /// Whom the policy is asked of as the schedule fires. What whoever runs the
    /// instance made stands as they do. Any other maker lends it nothing, since
    /// it outlives them.
    var grantee: String { isAdministrators ? maker : Principal.schedule(id) }
    
    /// Whether whoever runs the instance made it.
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
    
    // MARK: - Private
}
