//
//  CapabilitySet.swift
//  Forge
//
//  Created by JSilver on 10/24/26.
//

import Foundation

/// What a run is lent by whoever puts the daemon together: a shell to run
/// commands in, an agent to speak to, the resources a workflow reads, the
/// services registered with the daemon, and what keeps the pieces of a fan-out
/// apart.
struct CapabilitySet: Sendable {
    // MARK: - Property
    let shell: any ShellExecuting
    let agent: any AgentServing
    let resources: any ResourceReading
    let services: ServiceMessenger
    let isolation: any ConcurrentWorkIsolating
    
    // MARK: - Initializer
    init(
        shell: any ShellExecuting,
        agent: any AgentServing,
        resources: any ResourceReading,
        services: ServiceMessenger,
        isolation: any ConcurrentWorkIsolating
    ) {
        self.shell = shell
        self.agent = agent
        self.resources = resources
        self.services = services
        self.isolation = isolation
    }
    
    // MARK: - Public
    // MARK: - Private
}
