//
//  CapabilitySet+Testing.swift
//  ForgeTests
//
//  Created by JSilver on 12/28/26.
//

@testable import Forge
import Foundation

extension CapabilitySet {
    /// The pieces of a fan-out are kept apart as the daemon keeps them.
    init(
        shell: any ShellExecuting,
        agent: any AgentServing,
        resources: any ResourceReading,
        services: ServiceMessenger
    ) {
        self.init(
            shell: shell,
            agent: agent,
            resources: resources,
            services: services,
            isolation: AgentSessionIsolation()
        )
    }
}
