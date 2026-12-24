//
//  CapabilitySet.swift
//  Forge
//
//  Created by JSilver on 10/24/26.
//

import Foundation

// What the host lends the verbs that reach outside the program: a shell to
// run commands in, an agent to speak to, the resources a workflow reads, and
// the services registered with the daemon.
struct CapabilitySet: Sendable {
    // MARK: - Property
    let shell: any ShellExecuting
    let agent: any AgentServing
    let resources: any ResourceReading
    let services: ServiceMessenger

    // MARK: - Initializer
    init(
        shell: any ShellExecuting,
        agent: any AgentServing,
        resources: any ResourceReading,
        services: ServiceMessenger
    ) {
        self.shell = shell
        self.agent = agent
        self.resources = resources
        self.services = services
    }

    // MARK: - Public
    // MARK: - Private
}
